# frozen_string_literal: true

# Fill organizations' blank "Connected since" date from the FileMaker archive and the portal.
# See OrganizationServices::ConnectedDates for the sources and their order.
#
# Dry-run by default. Set DRY_RUN=false to write changes.
#   bin/rails data:backfill_organization_connected_on              # preview, writes nothing
#   DRY_RUN=false bin/rails data:backfill_organization_connected_on   # fill blanks
namespace :data do
  desc "Fill blank organizations.connected_on from FileMaker and portal dates. Idempotent. DRY_RUN=false to execute."
  task backfill_organization_connected_on: :environment do
    dry_run = ENV["DRY_RUN"] != "false"
    results = OrganizationServices::BackfillConnectedOn.new(dry_run:).call.results

    puts "Filled by source:"
    OrganizationServices::ConnectedDates::SOURCES.each do |source, label|
      puts format("  %-32s %d", label, results[:filled][source])
    end
    puts "No credible date: #{results[:unresolved]}"
    puts
    puts "Sample:"
    results[:sample].each { |line| puts "  #{line}" }
    puts(dry_run ? "\nDRY RUN — nothing written. Set DRY_RUN=false to execute." : "\nDone.")
  end
end
