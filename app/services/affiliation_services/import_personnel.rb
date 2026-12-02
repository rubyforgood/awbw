module AffiliationServices
  # ADR-0011 layer 1: each FileMaker Personnel row that names one person and one org becomes a
  # Facilitator affiliation there, carrying the row's code. It doesn't look for one the portal
  # already holds: layer 5 folds duplicates. The exception is an exact twin (same dates and
  # status), which Affiliation won't save twice, so the row's code joins the twin's. A row it
  # can't place is skipped with its reason. An Inactive row is flagged inactive with no end date;
  # layer 2 (EndImportedPersonnel) dates its end and has to run next, since program status reads
  # only dates.
  #
  # Activity: runs with no Current.source, so its saves log nothing, then writes one create event
  # per new affiliation, dated when FileMaker entered the row, credited to who entered it, and
  # tagged with the run so UndoImportPersonnel can take one run back.
  class ImportPersonnel
    include FilemakerValues

    OUTCOMES = %i[created merged already_imported skipped failed].freeze
    BATCH_SIZE = 500
    ACTIVE = "active"
    INACTIVE = "inactive"
    PRIMARY_ROLES = %w[leader leaders liaison].freeze
    EARLIEST_START = Date.new(1990, 1, 1)

    attr_reader :results, :skip_reasons, :roles, :statuses

    def unmatched_staff = @staff.unmatched

    def initialize(run: nil, progress: nil)
      @run = run
      @progress = progress
      @results = OUTCOMES.index_with { [] }
      @skip_reasons = Hash.new(0)
      @roles = Hash.new(0)
      @statuses = Hash.new(0)
      @created = {}
      @trackers = {}
    end

    def call
      load_indexes
      read = 0
      Current.set(source: nil, user: nil) do
        FmPersonnel.order(:fm_id).find_in_batches(batch_size: BATCH_SIZE) do |rows|
          ActiveRecord::Base.transaction(requires_new: true) do
            ActiveRecord::Base.no_touching { rows.each { |row| import_row(row) } }
          end
          log_creations
          read += rows.size
          @progress&.call(read)
        end
      end
      self
    end

    private

    def load_indexes
      @people = FilemakerCodeIndex.new(Person)
      @organizations = FilemakerCodeIndex.new(Organization)
      @imported = FilemakerCodeIndex.new(Affiliation)
      @projects = FmProject.all.index_by(&:fm_id)
      @agency_cards = FmRolodex.agency_cards.pluck(:fm_id).to_set
      @rolodex_cards = FmRolodex.pluck(:fm_id).to_set
      @staff = StaffTranslation.new
      @import_user_id = Setting.import_user&.id
    end

    def import_row(row)
      data = row.data
      label = "#{row.fm_id} #{data["Name"].to_s.squish}".squish
      return record(:already_imported, label) if @imported.include?(row.fm_id)

      tally(data)
      reason, detail = question(row)
      return skip(label, reason, detail) if reason

      create(row, label)
    end

    # Why this row can't be placed, as [reason, detail], or nil when it can.
    def question(row)
      data = row.data
      start = parse_date(data["DateEntered"])
      return [ "status is neither Active nor Inactive", data["Status"].to_s.squish.presence || "blank" ] unless status(row)
      return [ "no readable start date", data["DateEntered"].presence ] unless start
      return [ "start date before #{EARLIEST_START.year}", start.iso8601 ] if start < EARLIEST_START
      return [ "start date in the future", start.iso8601 ] if start > Date.current
      return person_question(data["PersonID"]) if person_id(row).nil?
      return organization_question(data["ProjectID"]) if organization_id(row).nil?

      finish = project_closed_on(row)
      return [ "Active in FileMaker, but its project is closed", finish.iso8601 ] if status(row) == ACTIVE && finish
      [ "project closed before the row was entered", finish.iso8601 ] if finish && finish < start
    end

    def person_question(code)
      return [ "names no person" ] if code.blank?
      return [ "names an agency card, not a person", code ] if @agency_cards.include?(code)
      return [ "no Rolodex card for the person in the FileMaker archive", code ] unless @rolodex_cards.include?(code)

      [ @people.ids(code).empty? ? "person wasn't imported" : "person code is on several people", code ]
    end

    def organization_question(code)
      return [ "names no project" ] if code.blank?

      [ @organizations.ids(code).empty? ? "no org carries the project code" : "project code is on several orgs", code ]
    end

    def create(row, label)
      data = row.data
      start = parse_date(data["DateEntered"])
      affiliation = Affiliation.new(
        type: Affiliation::TYPE_FACILITATOR, title: nil, start_date: start, end_date: nil,
        inactive: status(row) == INACTIVE, inactive_supplied: true, primary_contact: primary_contact?(row),
        person_id: person_id(row), organization_id: organization_id(row), filemaker_code: row.fm_id,
        created_by_id: @staff.user_id_for(data["EnteredBy"]) || @import_user_id,
        updated_by_id: @staff.user_id_for(data["ModifiedBy"]) || @import_user_id,
        created_at: start.in_time_zone, updated_at: parse_date(data["DateTimeModified"])&.in_time_zone || start.in_time_zone
      )
      return join_twin(affiliation, row, label) if !affiliation.save && affiliation.errors.empty?
      return failed(affiliation, label) if affiliation.new_record?

      note(affiliation, row)
      @imported.add(row.fm_id, affiliation.id)
      @created[affiliation.id] = affiliation
      record(:created, "#{label} → affiliation ##{affiliation.id}")
    end

    def join_twin(affiliation, row, label)
      twin = Affiliation.facilitators.find_by(
        person_id: affiliation.person_id, organization_id: affiliation.organization_id, start_date: affiliation.start_date,
        end_date: affiliation.end_date, inactive: affiliation.inactive, title: nil
      )
      return failed(affiliation, label) unless twin

      twin.update!(filemaker_code: Affiliation.join_filemaker_codes(twin.filemaker_code, row.fm_id))
      note(twin, row)
      @imported.add(row.fm_id, twin.id)
      record(:merged, "#{label} → identical to affiliation ##{twin.id}")
    end

    def log_creations
      @created.each_value do |affiliation|
        properties = Analytics::EventBuilder.lifecycle("create", affiliation)[:properties]
          .merge(attributes: affiliation.attributes.except("created_at", "updated_at").compact_blank,
                 source: PersonnelImportNote::SOURCE, run: @run)
        tracker_for(affiliation.created_by_id).track(PersonnelImportNote::CREATE_EVENT, properties.compact, time: affiliation.created_at)
      end
    ensure
      @created.clear
    end

    def tracker_for(user_id)
      @trackers[user_id] ||= Ahoy::Tracker.new(user: user_id && User.find_by(id: user_id))
    end

    def note(affiliation, row)
      data = row.data
      body = "FileMaker Personnel #{row.fm_id} on project #{data["ProjectID"]}: " \
             "role #{data["Role"].to_s.squish.presence || "(blank)"}, status #{data["Status"].to_s.squish}."
      notes = data["Notes"].to_s.squish
      body += " Notes: \"#{notes}\"" if notes.present?
      affiliation.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC, body:)
    end

    def status(row)
      value = row.data["Status"].to_s.squish.downcase
      value if [ ACTIVE, INACTIVE ].include?(value)
    end

    def primary_contact?(row)
      PRIMARY_ROLES.include?(row.data["Role"].to_s.squish.downcase)
    end

    def project_closed_on(row)
      project = @projects[row.data["ProjectID"].to_s.strip]
      return unless project

      parse_date(project.data["CloseDate"]) || parse_date(project.data["EndDate"])
    end

    def person_id(row)
      ids = @people.ids(row.data["PersonID"].to_s)
      ids.first if ids.one?
    end

    def organization_id(row)
      ids = @organizations.ids(row.data["ProjectID"].to_s)
      ids.first if ids.one?
    end

    def tally(data)
      @roles[data["Role"].to_s.squish.presence || "(blank)"] += 1
      @statuses[data["Status"].to_s.squish.presence || "(blank)"] += 1
    end

    def skip(label, reason, detail = nil)
      @skip_reasons[reason] += 1
      record(:skipped, [ "#{label}: #{reason}", detail ].compact.join(" — "))
    end

    def failed(affiliation, label)
      record(:failed, "#{label}: #{affiliation.errors.full_messages.to_sentence.presence || "not saved"}")
    end

    def record(outcome, message)
      @results[outcome] << message
      nil
    end
  end
end
