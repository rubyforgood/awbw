# One-off: FileMaker kept the name someone goes by in MiddleName — "(Patty)". Makes it
# the first name and moves FileMaker's FirstName to "Other first name", brackets and
# quotes stripped. See PersonServices::SwapFmNicknames for the rules.
#
# Dry-run by default; prints each person's names before → after, new values in green
# (or starred when piped to a file). Edit the settings below, or override them with
# env vars when run with bin/rails runner (DRY_RUN=false, ACTOR_EMAIL=…, SKIP=a,b, …).
#
#   bin/rails runner scripts/swap_fm_nicknames.rb
#   load "scripts/swap_fm_nicknames.rb"   # from a Rails console

env_ids = ->(name) { ENV[name]&.split(",")&.map(&:strip)&.reject(&:empty?) }

# ---- Settings ---------------------------------------------------------------
dry_run = ENV["DRY_RUN"] != "false"
# The login the changes are credited to; required to write.
actor_email = ENV["ACTOR_EMAIL"]
# FileMaker Rolodex IDs to leave as is: a value that isn't a name, an honorific, and three
# bracketed values that may be a formal name or a pronunciation rather than a nickname.
skip_ids = env_ids["SKIP"] || %w[07714 43432 18313 13454 23042]
# FileMaker Rolodex IDs whose bracketed value is how to say the first name.
pronunciation_ids = env_ids["PRONUNCIATION"] || %w[27275]
# FileMaker Rolodex IDs whose bracketed value is the formal name; the first name stays.
other_name_ids = env_ids["OTHER_NAME"] || %w[32716 43640 29782 08578 35303]
# -----------------------------------------------------------------------------

actor = actor_email.presence && User.find_by!(email: actor_email)
raise "Set actor_email to the login these changes are credited to." if !dry_run && actor.nil?

puts "Crediting changes to #{actor.email}" if actor
service = PersonServices::SwapFmNicknames.new(dry_run:, actor:, skip: skip_ids, pronunciation: pronunciation_ids,
                                              other_name: other_name_ids).call

fields = PersonServices::SwapFmNicknames::NAME_FIELDS
labels = [ "First", "Other first", "Middle", "Last", "Pronunciation" ]
headers = [ "Person", *labels, *labels.map { |label| "→ #{label}" }, "FM row", "FM middle", "Note" ]
mark = ->(text) { $stdout.tty? ? "\e[32m#{text}\e[0m" : "*#{text}" }

service.changes.group_by(&:outcome).sort_by { |outcome, _| PersonServices::SwapFmNicknames::OUTCOMES.keys.index(outcome) }.each do |outcome, changes|
  next if outcome == :unchanged

  changes = changes.sort_by { |change| change.before.values_at("last_name", "first_name").map { |name| name.to_s.downcase } }
  rows = changes.map do |change|
    changed = fields.map { |field| change.before[field].to_s != change.after[field].to_s }
    after = change.after.values_at(*fields).zip(changed).map { |value, new| new ? mark[value.to_s] : value.to_s }
    [ "##{change.person.id}", *change.before.values_at(*fields).map(&:to_s), *after,
      change.fm_id, change.fm_middle_name.to_s, change.reason.to_s ]
  end
  visible = ->(cell) { cell.gsub(/\e\[\d+m/, "") }
  widths = headers.each_index.map { |i| ([ headers[i] ] + rows.map { |row| visible[row[i]] }).map(&:length).max }
  line = ->(cells) { cells.each_with_index.map { |cell, i| cell + " " * (widths[i] - visible[cell].length) }.join(" | ").rstrip }

  puts "\n#{PersonServices::SwapFmNicknames::OUTCOMES[outcome]}: #{changes.size}"
  puts line[headers]
  puts widths.map { |width| "-" * width }.join("-+-")
  rows.each { |row| puts line[row] }
end

puts "\nNothing to do: #{service.counts[:unchanged]}"
puts(dry_run ? "\nDRY RUN — nothing written. Set DRY_RUN=false to execute." : "\nDone.")
