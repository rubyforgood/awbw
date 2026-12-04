module AffiliationServices
  # ADR-0011 layer 1: each FileMaker Personnel row that names one person and one org becomes a
  # Facilitator affiliation there, carrying the row's code. It doesn't look for one the portal
  # already holds: layer 5 folds duplicates. A row it can't place is skipped with its reason. An
  # Inactive row is flagged inactive with no end date; layer 2 (EndImportedPersonnel) dates its end
  # and has to run next, since program status reads only dates. Batches, twins and activity are
  # ArchiveRowImport's.
  class ImportPersonnel
    include FilemakerValues
    include ArchiveRowImport

    SOURCE = PersonnelImportNote::SOURCE
    ACTIVE = "active"
    INACTIVE = "inactive"
    PRIMARY_ROLES = %w[leader leaders liaison].freeze
    EARLIEST_START = Date.new(1990, 1, 1)

    attr_reader :roles, :statuses

    def initialize(...)
      super
      @roles = Hash.new(0)
      @statuses = Hash.new(0)
    end

    private

    def archive = FmPersonnel

    def load_indexes
      load_people
      @organizations = FilemakerCodeIndex.new(Organization)
      @projects = FmProject.all.index_by(&:fm_id)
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
      save_new(affiliation, row, label)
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

    def organization_id(row)
      ids = @organizations.ids(row.data["ProjectID"].to_s)
      ids.first if ids.one?
    end

    def tally(data)
      @roles[data["Role"].to_s.squish.presence || "(blank)"] += 1
      @statuses[data["Status"].to_s.squish.presence || "(blank)"] += 1
    end
  end
end
