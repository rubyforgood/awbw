# One-off: fill organizations' blank "Connected since" date from the FileMaker archive and
# the portal. See OrganizationServices::ConnectedDates for the sources and their order.
#
# Dry-run by default. Set DRY_RUN=false to write changes.
#   bin/rails runner scripts/backfill_organization_connected_on.rb
#   DRY_RUN=false bin/rails runner scripts/backfill_organization_connected_on.rb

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
