# One-off: fill people's blank middle name from the FileMaker Rolodex rows their codes
# point to. See PersonServices::ImportFmMiddleNames for what's left out and why.
#
# Dry-run by default; lists every person in each outcome. Edit the settings below, or
# override them with env vars when run with bin/rails runner (DRY_RUN=false, ACTOR_EMAIL=…,
# SKIP=a,b).
#
#   bin/rails runner scripts/import_fm_middle_names.rb
#   load "scripts/import_fm_middle_names.rb"   # from a Rails console

# ---- Settings ---------------------------------------------------------------
dry_run = ENV["DRY_RUN"] != "false"
# The login the changes are credited to; required to write.
actor_email = ENV["ACTOR_EMAIL"]
# FileMaker Rolodex IDs to leave as is: a placeholder, two surname particles fixed by hand,
# and a business name split across the name fields.
skip_ids = ENV["SKIP"]&.split(",")&.map(&:strip) || %w[17306 34815 17677 17986]
# -----------------------------------------------------------------------------

actor = actor_email.presence && User.find_by!(email: actor_email)
raise "Set actor_email to the login these changes are credited to." if !dry_run && actor.nil?

puts "Crediting changes to #{actor.email}" if actor
results = PersonServices::ImportFmMiddleNames.new(dry_run:, actor:, skip: skip_ids).call.results

PersonServices::ImportFmMiddleNames::OUTCOMES.each do |outcome, heading|
  puts "\n#{heading}: #{results[outcome][:count]}"
  results[outcome][:lines].each { |line| puts "  #{line}" } unless outcome == :already_set
end
puts(dry_run ? "\nDRY RUN — nothing written. Set dry_run = false to write." : "\nDone.")
