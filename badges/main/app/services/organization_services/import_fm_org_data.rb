module OrganizationServices
  # Fills the portal organizations that already carry FileMaker codes from the archive rows
  # behind those codes (FmOrganization, FmProject) — what ImportFromFilemaker brings onto an
  # organization, without its creating, nesting or folding:
  #   * blank fields (website, description, mission, organization type, school), and the
  #     created/updated-by staff when unstamped
  #   * the rows' addresses, phones and email, each carrying its archive row's ID as its code
  #   * each project's locality and districts, onto the program's address in its city
  #
  # Rows retired in FileMaker (RETIRED_RECORDS) or left nameless fill nothing, as in the full
  # import; a retired duplicate (RETIRED_DUPLICATE_OF) still fills the organization it duplicated.
  # No organization is created, none is nested under its FileMaker parent, nothing is folded,
  # and agency Rolodex cards aren't read. A code carried by several organizations fills only
  # the one FileMaker means (FilemakerNames) — the one named as the code's row is, else the only
  # one answering to some code it carries — or none when that's unclear; each is in #shared_codes. Where the portal
  # already holds a different value it keeps its own, noted in #differences and as a comment on it.
  class ImportFmOrgData < ImportFromFilemaker
    OUTCOMES = %i[filled unchanged skipped failed].freeze

    attr_reader :shared_codes

    def initialize(...)
      super
      @results = OUTCOMES.index_with { [] }
      @shared_codes = []
      @meant = {}
    end

    # Each organization fills on its own, so a dry run can roll back batch by batch instead of
    # holding the whole run in one transaction, which outgrows a production console's memory.
    def rolls_back_each_batch? = true

    def call
      @tracker = Ahoy::Tracker.new
      @wanted = @fm_ids
      @codes = FilemakerCodeIndex.new(Organization)
      projects = FmProject.all.to_a
      @projects = projects.index_by(&:fm_id)
      @fm_organizations = FmOrganization.all.index_by(&:fm_id)
      @names = FilemakerNames.new(projects:)
      load_archive_contacts
      read = 0
      scope = Organization.where.not(filemaker_code: [ nil, "" ]).includes(:addresses, :contact_methods)
      scope.find_in_batches(batch_size: BATCH_SIZE) do |batch|
        batch = batch.select { |organization| organization.filemaker_codes.any? { |code| wanted?(code) } }
        import_batch(batch) { |organization| fill_organization(organization) }
        @progress&.call(read += batch.size)
      end
      self
    end

    private

    def import_batch(rows, &)
      return super unless @dry_run

      ActiveRecord::Base.transaction(requires_new: true) do
        super
        raise ActiveRecord::Rollback
      end
    end

    # The organization's FileMaker organization rows first, so their type and stamps lead.
    def fill_organization(organization)
      label = "##{organization.id} #{organization.name}".squish
      ignored, live = organization.filemaker_codes.filter_map { |code| @fm_organizations[code] || @projects[code] }
                                  .partition { |row| ignored?(row) }
      rows = live.select { |row| means?(organization, row.fm_id) }
                 .sort_by { |row| [ row.is_a?(FmProject) ? 1 : 0, row.fm_id ] }
      return record(:skipped, "#{label}: #{skip_reason(ignored, live)}") if rows.empty?

      kept = fill(organization, combined_attributes(rows))
      stamp(organization, rows.first.data)
      rows.each { |row| add_addresses(organization, @addresses.fetch(row.fm_id, [])) }
      rows.grep(FmProject).each { |project| place_project(organization, project) }
      rows.each { |row| add_phones(organization, @phones.fetch(row.fm_id, [])) }
      fill_email(organization, rows.flat_map { |row| @emails.fetch(row.fm_id, []).map { |email| email.data["EmailAddress"] } })
      changed = organization.changed_for_autosave?
      return failed(organization, label) unless organization.save

      note_differences(organization, rows.first, label, kept) if kept.any?
      record(changed ? :filled : :unchanged, "#{label} (#{rows.map(&:fm_id).join(", ")})")
    end

    def skip_reason(ignored, live)
      return "its codes (#{live.map(&:fm_id).join(", ")}) are shared, and fill another organization or none" if live.any?
      return "only retired or nameless FileMaker rows behind its codes (#{ignored.map(&:fm_id).join(", ")})" if ignored.any?

      "no FileMaker organization or project behind its codes"
    end

    # Rows staff retired in FileMaker or left nameless, which the full import leaves out too. A
    # retired duplicate still fills, since it folds into the organization it duplicated.
    def ignored?(row)
      return false if duplicate_of(row.fm_id)

      retired_record?(row.fm_id) || (row.is_a?(FmProject) ? project_name(row) : organization_name(row)).blank?
    end

    def means?(organization, code)
      ids = @codes.ids(code)
      return true if ids.size < 2

      @meant.fetch(code) { @meant[code] = meant(code, Organization.where(id: ids).order(:id).to_a) } == organization.id
    end

    # Of the organizations sharing a code, the one named as the code's row is, else the only one
    # answering to some code it carries. None when several do, or none does.
    def meant(code, carriers)
      matches = carriers.select { |carrier| @names.named_as?(carrier, code) }
      matches = carriers.select { |carrier| @names.answers?(carrier) } if matches.empty?
      chosen = matches.sole if matches.one?
      outcome = if chosen
        "filled ##{chosen.id} #{chosen.name}"
      else
        "filled none, as #{matches.any? ? "several answer" : "none answers"} to it"
      end
      @shared_codes << "#{code} “#{@names.code_name(code)}”: on #{carriers.map { |carrier| "##{carrier.id}" }.join(", ")} — #{outcome}"
      chosen&.id
    end

    # One set of fields across every row behind the organization: the first row holding a
    # value wins, and the type comes whole from the first row naming one.
    def combined_attributes(rows)
      sets = rows.map { |row| row.is_a?(FmProject) ? project_attributes(row.data) : organization_attributes(row.data) }
      combined = sets.reduce { |mine, theirs| mine.merge(theirs) { |_key, held, value| held.presence || value } }
      typed = sets.find { |attributes| attributes[:organization_type] }
      typed ? combined.merge(organization_type_other: nil, **typed.slice(*TYPE_FIELDS)) : combined
    end
  end
end
