module AffiliationServices
  # ADR-0011 layer 4, titles: a person's Rolodex card names the organization they work at (OrgID)
  # and their title there. The title goes onto the untitled job affiliation they hold there — the
  # open one first, then the one FileMaker saved last — so layer 5 folds by title. A person with
  # no untitled job there gets a titled one, open, with no start date (ADR-0003 D1). A job already
  # holding the title (ignoring case) is left alone, so a rerun changes nothing. A card with no
  # title still says where they work: one naming an org they hold nothing at gets an untitled job,
  # ended on the card's last save when the card marks them gone. Rows staff should check are made
  # and listed in #flagged. Batches and activity are ArchiveRowImport's.
  class TitleJobsFromRolodex
    include FilemakerValues
    include ArchiveRowImport

    SOURCE = PersonnelImportNote::ROLODEX_SOURCE
    OTHER_TITLE = "made beside a job there with another title".freeze
    NOTHING_OPEN = "made open, but every other affiliation they hold there has ended".freeze
    GONE_STATUSES = %w[inactive deceased].freeze

    attr_reader :flagged

    def initialize(...)
      super
      @results[:titled] = []
      @results[:already_titled] = []
      @results[:already_affiliated] = []
      @flagged = Hash.new { |hash, reason| hash[reason] = [] }
    end

    private

    # Cards naming an organization; an agency's own card describes the agency, not a person.
    def archive
      FmRolodex.where.not(id: FmRolodex.agency_cards.select(:id))
               .where("JSON_UNQUOTE(JSON_EXTRACT(data, '$.OrgID')) NOT IN ('', 'null')")
    end

    def load_indexes
      load_people
      @organizations = FilemakerCodeIndex.new(Organization)
    end

    def import_row(card)
      label = "#{card.fm_id} at #{card.data["OrgID"]}".squish
      return skip(label, "the card is marked for deletion in FileMaker") if flag?(card.data["Delete"])

      title = title(card)
      return skip(label, "titled #{Affiliation::FACILITATOR_LABEL}, which only Personnel makes") if title == Affiliation::FACILITATOR_LABEL

      person_id = person_id(card)
      return skip(label, *person_question(card.fm_id)) unless person_id

      organization_id = place(card, person_id)
      return skip(label, *organization_question(card.data["OrgID"])) unless organization_id

      held = Affiliation.where(person_id:, organization_id:).to_a
      return untitled_job(card, person_id, organization_id, held, label) if title.blank?

      jobs = held.select(&:job?)
      return record(:already_titled, label) if jobs.any? { |job| job.title.to_s.casecmp?(title) }

      untitled = jobs.select { |job| job.title.nil? }.min_by { |job| [ job.inactive_on? ? 1 : 0, -job.updated_at.to_i ] }
      return give_title(untitled, card, title, label) if untitled

      made = @results[:created].size
      save_new(build(card, person_id, organization_id, title), card, label)
      flag(label, held) if @results[:created].size > made
    end

    def untitled_job(card, person_id, organization_id, held, label)
      return record(:already_affiliated, label) if held.any?

      job = build(card, person_id, organization_id, nil)
      job.assign_attributes(inactive: true, end_date: job.created_at.to_date) if gone?(card)
      save_new(job, card, label)
    end

    def gone?(card)
      GONE_STATUSES.include?(card.data["Status"].to_s.strip.downcase)
    end

    # A card carries no code of its own for the job, so an identical job is one it already titled.
    def join_twin(_affiliation, _card, label) = record(:already_titled, label)

    def person_id(card)
      ids = @people.ids(card.fm_id)
      ids.first if ids.one?
    end

    # The org the card's OrgID names; when several carry it, the one they hold an affiliation at.
    def place(card, person_id)
      ids = @organizations.ids(card.data["OrgID"].to_s)
      return ids.first unless ids.many?

      held = Affiliation.where(person_id:, organization_id: ids).distinct.pluck(:organization_id)
      held.first if held.one?
    end

    def organization_question(code)
      return [ "organization wasn't imported", code ] if @organizations.ids(code.to_s).empty?

      [ "organization code is on several orgs, and they're affiliated with none or several of them", code ]
    end

    def give_title(job, card, title, label)
      job.title = title
      return failed(job, label) unless job.save

      job.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC,
                           body: "Titled #{title} from their FileMaker Rolodex card #{card.fm_id}, which names #{card.data["OrgID"]}.")
      record(:titled, "#{label} → affiliation ##{job.id}")
    end

    # FileMaker doesn't record when they took the title, so it's added the day the card was last saved.
    def build(card, person_id, organization_id, title)
      data = card.data
      staff_id = @staff.user_id_for(data["ModifiedBy"]) || @staff.user_id_for(data["EnteredBy"]) || @import_user_id
      saved = (parse_date(data["DateTimeModified"]) || parse_date(data["DateEntered"]))&.in_time_zone || Time.current
      Affiliation.new(
        type: Affiliation::TYPE_JOB, title:, person_id:, organization_id:, inactive: false,
        created_by_id: staff_id, updated_by_id: staff_id, created_at: saved, updated_at: saved
      )
    end

    def flag(label, held)
      @flagged[OTHER_TITLE] << label if held.any? { |affiliation| affiliation.job? && affiliation.title.present? }
      @flagged[NOTHING_OPEN] << label if held.any? && held.all?(&:inactive_on?)
    end

    def note(affiliation, card)
      return untitled_note(affiliation, card) if affiliation.title.nil?

      affiliation.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC,
                                   body: "From their FileMaker Rolodex card #{card.fm_id} at #{card.data["OrgID"]}: title #{affiliation.title}. " \
                                         "FileMaker doesn't record when they started.")
    end

    def untitled_note(affiliation, card)
      body = "From their FileMaker Rolodex card #{card.fm_id} at #{card.data["OrgID"]}, which gives no title: " \
             "they work there in a role FileMaker didn't record. FileMaker doesn't record when they started."
      if affiliation.inactive
        body += " The card marks them #{card.data["Status"].to_s.strip}, so it ends #{affiliation.end_date.iso8601}, the day FileMaker last saved the card."
      end
      affiliation.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC, body:)
    end

    def title(card)
      clip(card.data["Title"].to_s.squish)
    end
  end
end
