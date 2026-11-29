module OrganizationServices
  # Fills the portal organizations that already carry FileMaker codes from the archive rows
  # behind those codes (FmOrganization, FmProject) — what ImportFromFilemaker brings onto an
  # organization, without its creating, nesting or folding:
  #   * blank fields (website, description, mission, organization type, school), and the
  #     created/updated-by staff when unstamped
  #   * the rows' addresses, phones and email, each carrying its archive row's ID as its code
  #   * each project's locality and districts, onto the program's address in its city
  #
  # No organization is created, none is nested under its FileMaker parent, nothing is folded,
  # and agency Rolodex cards aren't read. A code carried by several organizations fills only
  # the one FileMaker means (FilemakerNames), each listed in #shared_codes. Where the portal
  # already holds a different value it keeps its own, listed in #differences for the report.
  class ImportFilemakerData < ImportFromFilemaker
    OUTCOMES = %i[filled unchanged skipped failed].freeze
    DIFFERENCES_COMMENTED = false

    attr_reader :shared_codes

    def initialize(...)
      super
      @results = OUTCOMES.index_with { [] }
      @shared_codes = []
    end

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

    # The organization's FileMaker organization rows first, so their type and stamps lead.
    def fill_organization(organization)
      label = "##{organization.id} #{organization.name}".squish
      rows = organization.filemaker_codes.filter_map { |code| @fm_organizations[code] || @projects[code] }
                         .select { |row| means?(organization, row.fm_id) }
                         .sort_by { |row| [ row.is_a?(FmProject) ? 1 : 0, row.fm_id ] }
      return record(:skipped, "#{label}: no FileMaker organization or project behind its codes") if rows.empty?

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

    # A code on several organizations fills only the one FileMaker means.
    def means?(organization, code)
      ids = @codes.ids(code)
      return true if ids.size < 2

      chosen = @names.pick(Organization.where(id: ids).order(:id).to_a)
      if chosen.id == organization.id
        @shared_codes << "#{code}: on #{ids.map { |id| "##{id}" }.join(", ")} — filled ##{chosen.id} #{chosen.name}"
      end
      chosen.id == organization.id
    end

    # One set of fields across every row behind the organization: the first row holding a
    # value wins, and the type comes whole from the first row naming one.
    def combined_attributes(rows)
      sets = rows.map { |row| row.is_a?(FmProject) ? project_attributes(row.data) : organization_attributes(row.data) }
      combined = sets.reduce { |mine, theirs| mine.merge(theirs) { |_key, held, value| held.presence || value } }
      typed = sets.find { |attributes| attributes[:organization_type] }
      typed ? combined.merge(organization_type_other: nil, **typed.slice(*TYPE_FIELDS)) : combined
    end

    # Listed in the report only; the fills themselves are in the run's activity.
    def note_differences(organization, row, label, kept)
      lines = kept.map { |field, portal, archive| "#{field}: kept “#{portal}”, FileMaker has “#{archive}”" }
      @differences << "#{label} (#{row.fm_id}): #{lines.join('; ')}"
    end
  end
end
