# frozen_string_literal: true

# Bring FileMaker's organizations and projects into the portal (ADR-0008), as runs that can
# each be checked and reversed on their own. Affiliations come in through ADR-0011's tasks
# (fm:import_personnel), one FileMaker table per task:
#   0. fm:merge_same_named_organizations — OrganizationServices::MergeSameNamed: one place the
#      old app split by audience ("… Women's", "… Combined") becomes one organization. Run it
#      before the import and again after. fm:undo_import doesn't reverse it; its report lists
#      every merge for review first.
#   1. fm:import_organizations — OrganizationServices::ImportFromFilemaker, after
#      fm:import_people: organizations, projects (as programs nested under them), their
#      addresses, phones, emails, agencies' own Rolodex cards, and the organization a card
#      names for someone staffing an unimported project. Creates only organizations.
#   2. fm:import_fm_org_data — OrganizationServices::ImportFmOrgData: only fills the
#      organizations already carrying codes (blanks, addresses, phones, email, project
#      localities) — creates, nests and folds nothing, and reads no agency cards.
# Each is idempotent: a row whose code a record already carries is left alone.
#
# Dry-run by default. Set DRY_RUN=false to write changes; VERBOSE=true lists every row.
# A real run commits each batch as it goes, so stopping partway keeps what it finished and
# the rerun skips it. The full report is also saved as an ActiveStorage blob. Every record a
# run creates or fills is logged under the run's name, which fm:undo_import reverses. An
# organization someone is affiliated with is kept.
# FM_IDS names the archive rows to read, by their own ID — an organization, a project, an
# agency card or a personnel record (an organization and its projects come as a pair either
# way, since one can't be read without the other):
#   bin/rails fm:import_organizations                 # preview, writes nothing
#   DRY_RUN=false bin/rails fm:import_organizations   # create + link organizations
#   FM_IDS=ORG02184,P1630 DRY_RUN=false bin/rails fm:import_organizations   # just these rows
#   DRY_RUN=false bin/rails fm:undo_import RUN=fm-import-organizations-20261022134055
#   DRY_RUN=false bin/rails fm:purge_import_activity RUN=fm-import-organizations-20261022134055
namespace :fm do
  import_from_archive = lambda do |task_name, steps, undoable: true|
    unless Setting.import_user
      abort "No import user chosen — pick one on /admin/settings (Default people); it's credited as created_by/updated_by when FileMaker names no staffer we can resolve."
    end
    unless StaffAlias.exists?
      abort "No staff aliases recorded — run bin/rails data:load_staff_aliases FILE=… first, or every record is credited to the import user."
    end

    dry_run = ENV["DRY_RUN"] != "false"
    verbose = ENV["VERBOSE"] == "true"
    fm_ids = ENV["FM_IDS"].to_s.split(",").map(&:strip).compact_blank
    slug = "fm-#{task_name.dasherize}"
    report = []
    say = ->(line = "") { puts line; report << line }
    $stdout.sync = true

    begin
      run = "#{slug}-#{Time.current.strftime("%Y%m%d%H%M%S")}"
      Current.source = "fm_#{task_name}"
      say.("Run #{run}#{" (dry run)" if dry_run}")
      say.("Reading #{fm_ids.size} named row(s): #{fm_ids.join(", ")}") if fm_ids.any?
      started = Time.current
      imports = {}

      # A real run lets each batch commit as it goes. A dry run rolls back as a whole, or batch
      # by batch for a step whose batches stand alone (rolls_back_each_batch?).
      steps.each do |title, build|
        say.("\n#{title}…")
        progress = ->(read) { puts "  #{read} rows read — #{(Time.current - started).round}s" }
        import = build.call(fm_ids:, progress:, run:, dry_run:)
        if dry_run && !import.try(:rolls_back_each_batch?)
          ActiveRecord::Base.transaction do
            import.call
            raise ActiveRecord::Rollback
          end
        else
          import.call
        end
        imports[title] = import
      end

      imports.each do |title, import|
        say.("\n== #{title} ==")
        import.results.each do |outcome, messages|
          listed = import.class.const_defined?(:LISTED_OUTCOMES) ? import.class::LISTED_OUTCOMES : %i[failed skipped]
          next unless (verbose || listed.include?(outcome)) && messages.any?

          say.("\n#{outcome.to_s.humanize} (#{messages.size}):")
          messages.each { |message| say.("  #{message}") }
        end

        if import.try(:differences).present?
          say.("\nKept the portal's value where FileMaker differs (#{import.differences.size}, also left as a comment):")
          import.differences.each { |difference| say.("  #{difference}") }
        end

        if import.try(:shared_codes).present?
          say.("\nCodes on more than one organization — filled only the one FileMaker means, or none when unclear (#{import.shared_codes.size}):")
          import.shared_codes.each { |line| say.("  #{line}") }
        end

        if import.try(:code_mismatches).present?
          say.("\nCodes already on an organization FileMaker names differently — kept there, imported as their own (#{import.code_mismatches.size}, also a comment on it):")
          import.code_mismatches.each { |line| say.("  #{line}") }
        end

        if import.try(:nested).present?
          say.("\nNested under their FileMaker parent (ParentID) (#{import.nested.size}):")
          import.nested.each { |line| say.("  #{line}") }
        end

        if import.try(:unplaced).present?
          say.("\nProjects whose place couldn't be saved, missing a city or state (#{import.unplaced.size}):")
          import.unplaced.each { |line| say.("  #{line}") }
        end

        if import.try(:dropped_addresses).present?
          say.("\nAddresses missing a city or state, not imported — for AWBW to review (#{import.dropped_addresses.size}):")
          import.dropped_addresses.each { |line| say.("  #{line}") }
        end

        tallies = {
          "Organization types read as Other, kept as its description" => import.try(:unmatched_types),
          "Staff names no alias answers to (credited to the import user; record them with data:load_staff_aliases)" => import.try(:unmatched_staff),
          "Personnel Status values and how they were read" => import.try(:statuses),
          "Personnel roles" => import.try(:roles),
          "Address countries nothing translates (left blank)" => import.try(:unmatched_addresses)&.fetch(:country, nil),
          "Address states nothing translates (kept as typed)" => import.try(:unmatched_addresses)&.fetch(:state, nil),
          "Address types nothing translates (a person's left unknown; an organization's are work)" =>
            import.try(:unmatched_addresses)&.fetch(:address_type, nil),
          "Phone types nothing translates (left unknown)" => import.try(:unmatched_phone_types)
        }
        tallies.each do |heading, counts|
          next if counts.blank?

          say.("\n#{heading}:")
          counts.sort_by { |name, count| [ -count, name ] }.each { |name, count| say.("  #{count.to_s.rjust(5)}  #{name}") }
        end

        say.()
        import.results.each { |outcome, messages| say.("#{outcome.to_s.humanize.ljust(17)} #{messages.size}") }
      end

      say.("\nTook #{(Time.current - started).round}s.")
      say.(dry_run ? "\nDRY RUN — rolled back, nothing written. Set DRY_RUN=false to execute." : "\nDone.")
      say.("To reverse this run: DRY_RUN=false bin/rails fm:undo_import RUN=#{run}") if undoable && !dry_run
      say.("fm:undo_import doesn't reverse merges; the report above lists each one.") unless undoable
    rescue StandardError => e
      say.("\nStopped by #{e.class}: #{e.message}#{" — the batches before this one are saved; rerun to continue." unless dry_run}")
      raise
    ensure
      begin
        blob = ActiveStorage::Blob.create_and_upload!(
          io: StringIO.new(report.join("\n")), content_type: "text/plain",
          filename: "#{slug}-#{Time.current.strftime("%Y%m%d-%H%M%S")}#{"-dry-run" if dry_run}.txt"
        )
        puts "\nReport saved. Read it back with: bin/rails runner 'puts ActiveStorage::Blob.find(#{blob.id}).download'"
      rescue StandardError => e
        puts "\nCould not save the report (#{e.class}: #{e.message}) — copy the output above."
      end
    end
  end

  desc "Merge organizations that are one place under several names (audience versions, newer twins). Run before and after fm:import_organizations. DRY_RUN=false to execute."
  task merge_same_named_organizations: :environment do
    import_from_archive.call("merge_same_named_organizations", {
      "Same-name organizations" => ->(**options) { OrganizationServices::MergeSameNamed.new(**options) }
    }, undoable: false)
  end

  desc "Create organizations from the FileMaker archive (after fm:import_people). Idempotent. DRY_RUN=false to execute."
  task import_organizations: :environment do
    import_from_archive.call("import_organizations", {
      "Organizations and projects" => ->(**options) { OrganizationServices::ImportFromFilemaker.new(**options) }
    })
  end

  desc "Fill organizations already carrying FileMaker codes — blanks, addresses, phones, email, project localities — creating none. Idempotent. DRY_RUN=false to execute."
  task import_fm_org_data: :environment do
    import_from_archive.call("import_fm_org_data", {
      "Organizations already coded" => ->(**options) { OrganizationServices::ImportFmOrgData.new(**options) }
    })
  end

  desc "Reverse any FileMaker import run (RUN=fm-import-…) from the activity it logged. Dry-run by default; DRY_RUN=false to execute."
  task undo_import: :undo_import_people

  desc "Delete the activity one FileMaker run (RUN=fm-…) and its undo logged. Only once it's been undone, unless FORCE=true. DRY_RUN=false to execute."
  task purge_import_activity: :environment do
    run = ENV["RUN"].presence || abort("Name the run whose activity to delete: RUN=fm-… (the run prints it).")
    dry_run = ENV["DRY_RUN"] != "false"
    tagged = ->(key) { Ahoy::Event.where("JSON_UNQUOTE(JSON_EXTRACT(properties, '$.#{key}')) = ?", run) }
    events = tagged.("import_run").or(tagged.("undone_run")).or(tagged.("merge_run"))
    abort "No activity is tagged with #{run}." if events.none?
    unless tagged.("undone_run").exists? || ENV["FORCE"] == "true"
      abort "#{run} hasn't been undone — undo reads this activity, so deleting it leaves the run's records with nothing to reverse them. " \
            "Undo it first, or set FORCE=true to delete it anyway."
    end

    puts "Activity tagged with #{run}:"
    events.group(:name).order(:name).count.each { |name, count| puts "  #{count.to_s.rjust(6)}  #{name}" }
    total = events.count
    if dry_run
      puts "\nDRY RUN — #{total} events would be deleted. Set DRY_RUN=false to execute."
    else
      events.delete_all
      puts "\nDeleted #{total} events."
    end
  end
end
