# frozen_string_literal: true

# ADR-0011's affiliation layers, each its own run:
#   1. fm:import_personnel      — a Facilitator affiliation for every row that names one person and one org
#   2. fm:end_imported_personnel — dates the end of each imported Inactive row (run right after 1)
#   3. fm:import_people_to_orgs, then fm:end_imported_people_to_orgs — a job affiliation for every
#      people-to-organizations row, then an end date for each whose notes say the person left
#   4. fm:title_jobs_from_rolodex, then fm:primary_contacts_from_agency_cards and fm:link_work_addresses —
#      each person's Rolodex card titles their job at its org, each agency card's contact becomes its
#      primary contact, and affiliations point at the card's work address, run before the dedupe
#   5. fm:dedupe_imported_personnel, fm:dedupe_imported_people_to_orgs — folds each imported row
#      into the portal one for the same stretch, run last
#   fm:undo_import_personnel / fm:undo_import_people_to_orgs / fm:undo_title_jobs_from_rolodex RUN=…
#   takes one run's new affiliations back,
#   before the layers after it touch it.
#
# Each is a dry run by default: it does everything, prints the report, and rolls each batch back.
# Set DRY_RUN=false to write. A real run commits in batches, so a rerun skips what it finished. The
# report is saved as a blob, and the run logs one summary event pointing at it.
affiliation_run = lambda do |task_name, summary_event, source: AffiliationServices::PersonnelImportNote::SOURCE, &block|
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
    result = block.call(run:, say:, started:, dry_run:)
    say.("Took #{(Time.current - started).round}s.")
    say.(dry_run ? "\nDRY RUN — rolled back, nothing written. Set DRY_RUN=false to execute." : "\nDone.")
  rescue StandardError => e
    say.("\nStopped by #{e.class}: #{e.message}#{" — the batches before this one are saved; rerun to continue" unless dry_run}.")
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
        { source:, run:, report_blob_id: blob&.id,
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
    affiliation_run.call("fm:import_personnel", "import.affiliation") do |run:, say:, started:, dry_run:|
      total = FmPersonnel.count
      say.("Reading #{total} FileMaker Personnel rows…")
      progress = ->(read) { puts "  #{read} / #{total} rows read — #{(Time.current - started).round}s" }
      import = AffiliationServices::ImportPersonnel.new(run:, progress:, dry_run:).call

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
    affiliation_run.call("fm:end_imported_personnel", "end.affiliation") do |say:, started:, dry_run:, **|
      total = AffiliationServices::EndImportedPersonnel.new.candidates.count
      say.("Dating the end of #{total} imported Inactive Facilitator affiliations…")
      progress = ->(read) { puts "  #{read} / #{total} read — #{(Time.current - started).round}s" }
      ending = AffiliationServices::EndImportedPersonnel.new(progress:, dry_run:).call

      print_results.call(say, ending.results, %i[no_evidence no_personnel_row failed])
      sources = ending.sources.transform_keys { |source| AffiliationServices::PersonnelImportNote::END_SOURCES[source] }
      print_counts.call(say, "End dates, by where they came from", sources)
      ending
    end
  end

  desc "ADR-0011 layer 5: fold each imported Facilitator affiliation into the portal one for the same stretch. Dry run unless DRY_RUN=false."
  task dedupe_imported_personnel: :environment do
    affiliation_run.call("fm:dedupe_imported_personnel", "dedupe.affiliation") do |say:, started:, dry_run:, **|
      dedupe = AffiliationServices::DedupeImportedPersonnel.new
      total = dedupe.pairs.size
      say.("Checking #{total} person-and-org pairs holding an imported and a portal Facilitator affiliation…")
      dedupe = AffiliationServices::DedupeImportedPersonnel.new(progress: ->(read) { puts "  #{read} / #{total} — #{(Time.current - started).round}s" }, dry_run:).call

      print_results.call(say, dedupe.results, %i[merged listed])
      dedupe
    end
  end

  desc "Take one fm:import_personnel run back (RUN=fm-import-personnel-…), before layer 2 touches it. Dry run unless DRY_RUN=false."
  task undo_import_personnel: :environment do
    target = ENV["RUN"].presence || abort("Name the run to take back: RUN=fm-import-personnel-… (the import prints it).")
    affiliation_run.call("fm:undo_import_personnel", "undo.affiliation") do |say:, dry_run:, **|
      undo = AffiliationServices::UndoImportPersonnel.new(run: target, dry_run:)
      say.("Run #{target} created #{undo.ids.size} affiliations.")
      undo.call
      print_results.call(say, undo.results, %i[kept missing])
      undo
    end
  end

  desc "ADR-0011 layer 3: a job affiliation for every FileMaker people-to-organizations row that names one person and one org. Dry run unless DRY_RUN=false."
  task import_people_to_orgs: :environment do
    source = AffiliationServices::PersonnelImportNote::PEOPLE_TO_ORGS_SOURCE
    affiliation_run.call("fm:import_people_to_orgs", "import.affiliation", source:) do |run:, say:, started:, dry_run:|
      total = FmPeopleToOrganization.count
      say.("Reading #{total} FileMaker people-to-organizations rows…")
      progress = ->(read) { puts "  #{read} / #{total} rows read — #{(Time.current - started).round}s" }
      import = AffiliationServices::ImportPeopleToOrgs.new(run:, progress:, dry_run:).call

      print_results.call(say, import.results, %i[skipped failed])
      print_counts.call(say, "Skipped, by reason", import.skip_reasons)
      print_counts.call(say, "Organization code on several orgs, placed by", import.placements)
      import.flagged.each do |reason, labels|
        say.("\nImported, for staff to check — #{reason} (#{labels.size}):")
        labels.each { |label| say.("  #{label}") }
      end
      print_counts.call(say, "Titles read", import.titles)
      print_counts.call(say, "Staff names no alias answers to (credited to the import user)", import.unmatched_staff)
      say.("\nNext: bin/rails fm:end_imported_people_to_orgs — dates the end of each row whose notes say the person left.")
      say.("To take this run back first: bin/rails fm:undo_import_people_to_orgs RUN=#{run}")
      import
    end
  end

  desc "ADR-0011 layer 3: end each imported job affiliation whose people-to-organizations notes say the person left. Dry run unless DRY_RUN=false."
  task end_imported_people_to_orgs: :environment do
    source = AffiliationServices::PersonnelImportNote::PEOPLE_TO_ORGS_SOURCE
    affiliation_run.call("fm:end_imported_people_to_orgs", "end.affiliation", source:) do |say:, started:, dry_run:, **|
      total = AffiliationServices::EndImportedPeopleToOrgs.new.candidates.count
      say.("Dating the end of #{total} imported job affiliations whose notes say the person left…")
      progress = ->(read) { puts "  #{read} / #{total} read — #{(Time.current - started).round}s" }
      ending = AffiliationServices::EndImportedPeopleToOrgs.new(progress:, dry_run:).call

      print_results.call(say, ending.results, %i[no_evidence failed])
      ending
    end
  end

  desc "ADR-0011 layer 4: title each person's job at the org their Rolodex card names, making one when they have no untitled job there. Dry run unless DRY_RUN=false."
  task title_jobs_from_rolodex: :environment do
    source = AffiliationServices::PersonnelImportNote::ROLODEX_SOURCE
    affiliation_run.call("fm:title_jobs_from_rolodex", "import.affiliation", source:) do |run:, say:, started:, dry_run:|
      say.("Reading Rolodex cards that name an organization and a title…")
      progress = ->(read) { puts "  #{read} cards read — #{(Time.current - started).round}s" }
      titling = AffiliationServices::TitleJobsFromRolodex.new(run:, progress:, dry_run:).call

      print_results.call(say, titling.results, %i[skipped failed])
      print_counts.call(say, "Skipped, by reason", titling.skip_reasons)
      titling.flagged.each do |reason, labels|
        say.("\nMade, for staff to check — #{reason} (#{labels.size}):")
        labels.each { |label| say.("  #{label}") }
      end
      print_counts.call(say, "Staff names no alias answers to (credited to the import user)", titling.unmatched_staff)
      say.("\nNext: bin/rails fm:primary_contacts_from_agency_cards, then fm:link_work_addresses")
      say.("To take this run's new jobs back first: bin/rails fm:undo_title_jobs_from_rolodex RUN=#{run}")
      titling
    end
  end

  desc "ADR-0011 layer 4: turn primary contact on for the person each agency's Rolodex card names as its contact. Dry run unless DRY_RUN=false."
  task primary_contacts_from_agency_cards: :environment do
    affiliation_run.call("fm:primary_contacts_from_agency_cards", "update.affiliation") do |say:, started:, dry_run:, **|
      say.("Reading agency cards that name a contact…")
      progress = ->(read) { puts "  #{read} cards read — #{(Time.current - started).round}s" }
      contacts = AffiliationServices::PrimaryContactsFromAgencyCards.new(progress:, dry_run:).call

      print_results.call(say, contacts.results, %i[skipped failed])
      print_counts.call(say, "Skipped, by reason", contacts.skip_reasons)
      contacts
    end
  end

  desc "ADR-0011 layer 4: land each Rolodex card's work address on the person's org and point their affiliations there at it. Dry run unless DRY_RUN=false."
  task link_work_addresses: :environment do
    affiliation_run.call("fm:link_work_addresses", "update.affiliation") do |say:, started:, dry_run:, **|
      say.("Reading Rolodex cards with a work address…")
      progress = ->(read) { puts "  #{read} cards read — #{(Time.current - started).round}s" }
      linking = AffiliationServices::LinkWorkAddresses.new(progress:, dry_run:).call

      print_results.call(say, linking.results, %i[skipped failed])
      print_counts.call(say, "Skipped, by reason", linking.skip_reasons)
      linking.unmatched_addresses.each do |field, values|
        print_counts.call(say, "Address #{field.to_s.humanize(capitalize: false)} values nothing translates", values)
      end
      say.("\nNext: layer 5, the dedupes.")
      linking
    end
  end

  desc "Take one fm:title_jobs_from_rolodex run's new jobs back (RUN=fm-title-jobs-from-rolodex-…). Titles it gave stay. Dry run unless DRY_RUN=false."
  task undo_title_jobs_from_rolodex: :environment do
    target = ENV["RUN"].presence || abort("Name the run to take back: RUN=fm-title-jobs-from-rolodex-… (the task prints it).")
    source = AffiliationServices::PersonnelImportNote::ROLODEX_SOURCE
    affiliation_run.call("fm:undo_title_jobs_from_rolodex", "undo.affiliation", source:) do |say:, dry_run:, **|
      undo = AffiliationServices::UndoImportPersonnel.new(run: target, archive: FmRolodex, dry_run:)
      say.("Run #{target} created #{undo.ids.size} affiliations.")
      undo.call
      print_results.call(say, undo.results, %i[kept missing])
      undo
    end
  end

  desc "ADR-0011 layer 5: fold each imported job affiliation into the portal one with its title (or any title, when it has none), for the same stretch. Dry run unless DRY_RUN=false."
  task dedupe_imported_people_to_orgs: :environment do
    source = AffiliationServices::PersonnelImportNote::PEOPLE_TO_ORGS_SOURCE
    affiliation_run.call("fm:dedupe_imported_people_to_orgs", "dedupe.affiliation", source:) do |say:, started:, dry_run:, **|
      total = AffiliationServices::DedupeImportedPeopleToOrgs.new.pairs.size
      say.("Checking #{total} person-and-org pairs holding an imported and a portal job affiliation…")
      progress = ->(read) { puts "  #{read} / #{total} — #{(Time.current - started).round}s" }
      dedupe = AffiliationServices::DedupeImportedPeopleToOrgs.new(progress:, dry_run:).call

      print_results.call(say, dedupe.results, %i[merged listed])
      dedupe
    end
  end

  desc "Take one fm:import_people_to_orgs run back (RUN=fm-import-people-to-orgs-…), before its end step touches it. Dry run unless DRY_RUN=false."
  task undo_import_people_to_orgs: :environment do
    target = ENV["RUN"].presence || abort("Name the run to take back: RUN=fm-import-people-to-orgs-… (the import prints it).")
    source = AffiliationServices::PersonnelImportNote::PEOPLE_TO_ORGS_SOURCE
    affiliation_run.call("fm:undo_import_people_to_orgs", "undo.affiliation", source:) do |say:, dry_run:, **|
      undo = AffiliationServices::UndoImportPersonnel.new(run: target, archive: FmPeopleToOrganization, dry_run:)
      say.("Run #{target} created #{undo.ids.size} affiliations.")
      undo.call
      print_results.call(say, undo.results, %i[kept missing])
      undo
    end
  end
end
