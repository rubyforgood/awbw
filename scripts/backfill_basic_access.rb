# One-off: grant the global basic role to legacy invited/confirmed users so
# existing accounts can sign in after passwordless auth. Re-running is a no-op.
# No activity events are written; only new role rows are inserted.
#
#   bin/rails runner scripts/backfill_basic_access.rb
#   DRY_RUN=false bin/rails runner scripts/backfill_basic_access.rb

dry_run = ENV["DRY_RUN"] != "false"
now = Time.current
imported_at = Time.zone.local(2026, 1, 1)

stamped = User.where.not(welcome_instructions_sent_at: nil)
confirmed = User.where.not(confirmed_at: nil).where(welcome_instructions_sent_at: nil)
emailed = User.where(confirmed_at: nil).where(welcome_instructions_sent_at: nil).where.not(confirmation_sent_at: nil)

existing = Role.global.where(role: "basic").pluck(:user_id).to_set
rows = []

add = lambda do |user, granted_at|
  next if existing.include?(user.id)

  imported = user.created_at.nil? || user.created_at < imported_at
  rows << {
    user_id: user.id,
    role: "basic",
    granted_at: imported ? imported_at : (granted_at || now),
    created_at: now,
    updated_at: now
  }
  existing << user.id
end

stamped.find_each { |user| add.call(user, user.welcome_instructions_sent_at) }
confirmed.find_each { |user| add.call(user, user.confirmed_at) }
emailed.find_each { |user| add.call(user, user.confirmation_sent_at) }

puts "Legacy stamped: #{stamped.count}, confirmed without stamp: #{confirmed.count}, emailed without stamp: #{emailed.count}"
imports = rows.count { |row| row[:granted_at] == imported_at }
puts "Would grant basic to #{rows.size} " \
     "(#{imports} dated #{imported_at.to_date}, #{rows.size - imports} dated from this app)"

if dry_run
  puts "DRY RUN — nothing written. Set DRY_RUN=false to execute."
else
  Role.insert_all(rows) if rows.any?
  puts "Granted basic: #{rows.size}"
  puts "Users with basic: #{Role.global.where(role: "basic").count}"
end
