# One-off: fill people's blank middle name from the FileMaker Rolodex rows their codes
# point to. See PersonServices::ImportFmMiddleNames.
#
# Dry-run by default. Set DRY_RUN=false to write changes.
#   bin/rails runner scripts/import_fm_middle_names.rb
#   DRY_RUN=false bin/rails runner scripts/import_fm_middle_names.rb

dry_run = ENV["DRY_RUN"] != "false"
results = PersonServices::ImportFmMiddleNames.new(dry_run:).call.results

{
  filled: "Filled (first #{PersonServices::ImportFmMiddleNames::SAMPLE_SIZE} shown)",
  already_set: "Already set",
  kept: "Not applied — person already has a different middle name",
  conflicting: "Not applied — FileMaker rows disagree",
  nickname: "Not applied — FileMaker holds a nickname, not a middle name",
  other_name_field: "Not applied — already their first name, other first name, or pronunciation"
}.each do |outcome, heading|
  puts "#{heading}: #{results[outcome][:count]}"
  results[outcome][:sample].each { |line| puts "  #{line}" } unless outcome == :already_set
end
puts(dry_run ? "\nDRY RUN — nothing written. Set DRY_RUN=false to execute." : "\nDone.")
