# frozen_string_literal: true

# ADR-0011's Personnel layers, each its own run:
#   1. fm:import_personnel      — a Facilitator affiliation for every row that names one person and one org
#   2. fm:end_imported_personnel — dates the end of each imported Inactive row (run right after 1)
#   5. fm:dedupe_imported_personnel — folds each imported row into the portal one for the same stretch
#   fm:undo_import_personnel RUN=… takes one layer 1 run back, before layer 2 touches it.
#
# Each is a dry run by default: it does everything, prints the report, and rolls back. Set
# DRY_RUN=false to write. A real run commits in batches, so a rerun skips what it finished. The
# report is saved as a blob, and the run logs one summary event pointing at it.
personnel_run = lambda do |task_name, summary_event, &block|
  abort "Choose an import user on the app settings page first — new affiliations are credited to it." unless Setting.import_user

  dry_run = ENV["DRY_RUN"] != "false"
  run = "#{task_name.tr(":", "-").tr("_", "-")}-#{Time.current.strftime("%Y%m%d%H%M%S")}"
  report = []
  say = ->(line = "") { puts line; report << line }
  $stdout.sync = true
  started = Time.current
  say.("Run #{run}#{" (dry run)" if dry_run}")
  result = nil
  blob = nil

  begin
    ActiveRecord::Base.transaction do
      result = block.call(run:, say:, started:)
      raise ActiveRecord::Rollback if dry_run
    end
    say.("Took #{(Time.current - started).round}s.")
    say.(dry_run ? "\nDRY RUN — rolled back, nothing written. Set DRY_RUN=false to execute." : "\nDone.")
  rescue StandardError => e
    say.("\nStopped by #{e.class}: #{e.message} — the batches before this one are saved; rerun to continue.")
    raise
  ensure
    begin
      blob = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new(report.join("\n")), content_type: "text/plain", filename: "#{run}.txt"
      )
      puts "\nReport saved. Read it back with: bin/rails runner 'puts ActiveStorage::Blob.find(#{blob.id}).download'"
    rescue StandardError => e
      puts "\nCould not save the report (#{e.class}: #{e.message}) — copy the output above."
    end
    if result && !dry_run
      Ahoy::Tracker.new(user: Setting.import_user).track(
        summary_event,
        { source: AffiliationServices::PersonnelImportNote::SOURCE, run:, report_blob_id: blob&.id,
          **result.results.transform_values(&:size) }
      )
    end
  end
end

print_counts = lambda do |say, heading, counts|
  next if counts.blank?

  say.("\n#{heading}:")
  counts.sort_by { |name, count| [ -count, name.to_s ] }.each { |name, count| say.("  #{count.to_s.rjust(5)}  #{name}") }
end

print_results = lambda do |say, results, listed|
  say.("\n== Result ==")
  results.each { |outcome, messages| say.("#{outcome.to_s.humanize.ljust(18)} #{messages.size}") }
  listed.each do |outcome|
    messages = results[outcome]
    next if messages.empty?

    say.("\n#{outcome.to_s.humanize} (#{messages.size}):")
    messages.each { |message| say.("  #{message}") }
  end
end

namespace :fm do
  desc "ADR-0011 layer 1: a Facilitator affiliation for every FileMaker Personnel row that names one person and one org. Dry run unless DRY_RUN=false."
  task import_personnel: :environment do
    personnel_run.call("fm:import_personnel", "import.affiliation") do |run:, say:, started:|
      total = FmPersonnel.count
      say.("Reading #{total} FileMaker Personnel rows…")
      progress = ->(read) { puts "  #{read} / #{total} rows read — #{(Time.current - started).round}s" }
      import = AffiliationServices::ImportPersonnel.new(run:, progress:).call

      print_results.call(say, import.results, %i[skipped failed])
      print_counts.call(say, "Skipped, by reason", import.skip_reasons)
      print_counts.call(say, "Roles read", import.roles)
      print_counts.call(say, "Statuses read", import.statuses)
      print_counts.call(say, "Staff names no alias answers to (credited to the import user)", import.unmatched_staff)
      say.("\nNext: bin/rails fm:end_imported_personnel — Inactive rows count as running until it dates their end.")
      say.("To take this run back first: bin/rails fm:undo_import_personnel RUN=#{run}")
      import
    end
  end

  desc "ADR-0011 layer 2: date the end of each Facilitator affiliation imported from an Inactive Personnel row. Dry run unless DRY_RUN=false."
  task end_imported_personnel: :environment do
    personnel_run.call("fm:end_imported_personnel", "end.affiliation") do |say:, started:, **|
      total = AffiliationServices::EndImportedPersonnel.new.candidates.count
      say.("Dating the end of #{total} imported Inactive Facilitator affiliations…")
      progress = ->(read) { puts "  #{read} / #{total} read — #{(Time.current - started).round}s" }
      ending = AffiliationServices::EndImportedPersonnel.new(progress:).call

      print_results.call(say, ending.results, %i[no_evidence no_personnel_row failed])
      sources = ending.sources.transform_keys { |source| AffiliationServices::PersonnelImportNote::END_SOURCES[source] }
      print_counts.call(say, "End dates, by where they came from", sources)
      ending
    end
  end

  desc "ADR-0011 layer 5: fold each imported Facilitator affiliation into the portal one for the same stretch. Dry run unless DRY_RUN=false."
  task dedupe_imported_personnel: :environment do
    personnel_run.call("fm:dedupe_imported_personnel", "dedupe.affiliation") do |say:, started:, **|
      dedupe = AffiliationServices::DedupeImportedPersonnel.new
      total = dedupe.pairs.size
      say.("Checking #{total} person-and-org pairs holding an imported and a portal Facilitator affiliation…")
      dedupe = AffiliationServices::DedupeImportedPersonnel.new(progress: ->(read) { puts "  #{read} / #{total} — #{(Time.current - started).round}s" }).call

      print_results.call(say, dedupe.results, %i[merged listed])
      dedupe
    end
  end

  desc "Take one fm:import_personnel run back (RUN=fm-import-personnel-…), before layer 2 touches it. Dry run unless DRY_RUN=false."
  task undo_import_personnel: :environment do
    target = ENV["RUN"].presence || abort("Name the run to take back: RUN=fm-import-personnel-… (the import prints it).")
    personnel_run.call("fm:undo_import_personnel", "undo.affiliation") do |say:, **|
      undo = AffiliationServices::UndoImportPersonnel.new(run: target)
      say.("Run #{target} created #{undo.ids.size} affiliations.")
      undo.call
      print_results.call(say, undo.results, %i[kept missing])
      undo
    end
  end
end
