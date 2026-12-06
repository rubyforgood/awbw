# One-off: FileMaker kept the name someone goes by in MiddleName — "(Patty)". Makes it
# the first name and moves FileMaker's FirstName to "Other first name", brackets and
# quotes stripped. See PersonServices::SwapFmNicknames for the rules.
#
# Dry-run by default; prints a grid of every change. Set DRY_RUN=false to write.
# Per-row exceptions take comma-separated FileMaker Rolodex IDs:
#   SKIP=…           leave as is
#   PRONUNCIATION=…  the bracketed value is how to say the first name
#   OTHER_NAME=…     the bracketed value is the formal name; the first name stays
#
#   bin/rails runner scripts/swap_fm_nicknames.rb
#   DRY_RUN=false SKIP=… bin/rails runner scripts/swap_fm_nicknames.rb

ids = ->(name) { ENV[name].to_s.split(",").map(&:strip).reject(&:empty?) }
dry_run = ENV["DRY_RUN"] != "false"
service = PersonServices::SwapFmNicknames.new(dry_run:, skip: ids["SKIP"], pronunciation: ids["PRONUNCIATION"],
                                              other_name: ids["OTHER_NAME"]).call

headers = [ "Person", "Last name", "First name", "→ First name", "Other first name", "→ Other first name",
            "→ Pronunciation", "FM row", "FM first", "FM middle", "Note" ]
service.changes.group_by(&:outcome).sort_by { |outcome, _| PersonServices::SwapFmNicknames::OUTCOMES.keys.index(outcome) }.each do |outcome, changes|
  next if outcome == :unchanged

  rows = changes.sort_by { |change| [ change.person.last_name.to_s.downcase, change.person.first_name.to_s.downcase ] }.map do |change|
    person = change.person
    first_was = person.attribute_in_database(:first_name)
    other_was = person.attribute_in_database(:legal_first_name)
    [ "##{person.id}", person.last_name, first_was, change.attributes[:first_name], other_was,
      change.attributes[:legal_first_name], change.attributes[:pronunciation],
      change.fm_id, change.fm_first_name, change.fm_middle_name, change.reason ].map(&:to_s)
  end
  widths = headers.each_index.map { |i| ([ headers[i] ] + rows.map { |row| row[i] }).map(&:length).max }
  line = ->(cells) { cells.each_with_index.map { |cell, i| cell.ljust(widths[i]) }.join(" | ").rstrip }
  puts "\n#{PersonServices::SwapFmNicknames::OUTCOMES[outcome]}: #{changes.size}"
  puts line[headers]
  puts widths.map { |width| "-" * width }.join("-+-")
  rows.each { |row| puts line[row] }
end

puts "\nNothing to do: #{service.counts[:unchanged]}"
puts(dry_run ? "\nDRY RUN — nothing written. Set DRY_RUN=false to execute." : "\nDone.")
