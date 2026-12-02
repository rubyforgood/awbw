module AffiliationServices
  # ADR-0011 layer 3, import: each FileMaker people-to-organizations row becomes a job affiliation,
  # titled as FileMaker has it or untitled, never a Facilitator one (Personnel is the facilitator
  # record). It carries no start date (ADR-0003 D1); the row's DateEntered becomes created_at, so
  # it shows as "Added …". A row whose notes say the person left is flagged inactive with no end
  # date for EndImportedPeopleToOrgs to date, and DedupeImportedPeopleToOrgs folds duplicates.
  # Batches, twins and activity are ArchiveRowImport's.
  #
  # An OrgID on several orgs is placed by the first clue that settles it: a project the person
  # staffed, an affiliation they hold, an org named "… Combined". Clues naming several orgs, or
  # none, send the row to staff. Rows staff should check are imported and listed in #flagged.
  class ImportPeopleToOrgs
    include FilemakerValues
    include ArchiveRowImport

    SOURCE = PersonnelImportNote::PEOPLE_TO_ORGS_SOURCE
    COMBINED = /\bcombined\z/i
    NO_PERSONNEL = "no FileMaker Personnel row at this organization".freeze
    CARD_ELSEWHERE = "open, but their Rolodex card names another organization".freeze

    attr_reader :titles, :placements, :flagged

    def initialize(...)
      super
      @titles = Hash.new(0)
      @placements = Hash.new(0)
      @flagged = Hash.new { |hash, reason| hash[reason] = [] }
    end

    private

    def archive = FmPeopleToOrganization

    def load_indexes
      load_people
      @organizations = FilemakerCodeIndex.new(Organization)
      @project_orgs = FmProject.pluck(:fm_id, Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.OrgID'))")).to_h
      @card_orgs = FmRolodex.pluck(:fm_id, Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.OrgID'))")).to_h
      @staffed = Hash.new { |hash, person| hash[person] = Set.new }
      FmPersonnel.pluck(Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.PersonID'))"),
                        Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.ProjectID'))")).each do |person, project|
        @staffed[person.to_s.strip] << project.to_s.strip if person.present? && project.present?
      end
    end

    def import_row(row)
      data = row.data
      label = "#{row.fm_id} #{data["PersonID"]} at #{data["OrgID"]}".squish
      return record(:already_imported, label) if @imported.include?(row.fm_id)

      @titles[title(row) || "(untitled)"] += 1
      person_id = person_id(row)
      return skip(label, *person_question(data["PersonID"])) unless person_id

      entered = parse_date(data["DateEntered"])
      return skip(label, "no readable entry date", data["DateEntered"].presence) unless entered

      organization_id, clue = place(row, person_id)
      return skip(label, *organization_question(data["OrgID"])) unless organization_id

      @placements[clue] += 1 if clue
      save_new(build(row, person_id, organization_id, entered), row, label)
      flag(row, label) if @imported.include?(row.fm_id)
    end

    # The org the row's OrgID names, as [id, clue]; the clue is nil when only one org carries it.
    def place(row, person_id)
      ids = @organizations.ids(row.data["OrgID"].to_s)
      return [ ids.first ] unless ids.many?

      clues = {
        "a project they staffed" => -> { staffed_organization_ids(row) & ids },
        "an affiliation they hold" => -> { Affiliation.where(person_id:, organization_id: ids).distinct.pluck(:organization_id) },
        "the org named … Combined" => -> { Organization.where(id: ids).pluck(:id, :name).filter_map { |id, name| id if name.to_s.squish.match?(COMBINED) } }
      }
      clues.each do |clue, find|
        found = find.call
        return [] if found.many?
        return [ found.first, clue ] if found.one?
      end
      []
    end

    def staffed_organization_ids(row)
      @staffed[row.data["PersonID"].to_s.strip].flat_map { |project| @organizations.ids(project) }.uniq
    end

    def organization_question(code)
      return [ "names no organization" ] if code.blank?
      return [ "organization wasn't imported", code ] if @organizations.ids(code.to_s).empty?

      [ "organization code is on several orgs, and no clue settles which", code ]
    end

    def build(row, person_id, organization_id, entered)
      data = row.data
      staff_id = @staff.user_id_for(data["ModifiedBy"]) || @import_user_id
      Affiliation.new(
        type: Affiliation::TYPE_JOB, title: title(row), start_date: nil, end_date: nil,
        inactive: left?(row), inactive_supplied: true, person_id:, organization_id:, filemaker_code: row.fm_id,
        created_by_id: staff_id, updated_by_id: staff_id,
        created_at: entered.in_time_zone, updated_at: parse_date(data["ModificationTimeStamp"])&.in_time_zone || entered.in_time_zone
      )
    end

    def flag(row, label)
      person = row.data["PersonID"].to_s.strip
      organization = row.data["OrgID"].to_s.strip
      @flagged[NO_PERSONNEL] << label if @staffed[person].none? { |project| @project_orgs[project].to_s.strip == organization }
      card_organization = @card_orgs[person].to_s.strip
      @flagged[CARD_ELSEWHERE] << label if !left?(row) && card_organization.present? && card_organization != organization
    end

    def note(affiliation, row)
      data = row.data
      body = "FileMaker people-to-organizations #{row.fm_id} at #{data["OrgID"]}: #{title(row) ? "title #{title(row)}" : "untitled"}."
      notes = data["Notes"].to_s.squish
      body += " Notes: \"#{notes}\"" if notes.present?
      affiliation.comments.create!(topic: PersonnelImportNote::COMMENT_TOPIC, body:)
    end

    def title(row)
      clip(row.data["Title"].to_s.squish)
    end

    def left?(row)
      row.data["Notes"].to_s.match?(PersonnelEnd::LEFT_NOTE)
    end
  end
end
