# One-off: grant the temporary member role to active basic users so the
# member-gated portal content stays available to current users until paid
# memberships launch. Re-running is a no-op. No activity events are written.
#
#   bin/rails runner scripts/backfill_member_role.rb
#   DRY_RUN=false bin/rails runner scripts/backfill_member_role.rb

dry_run = ENV["DRY_RUN"] != "false"
now = Time.current

active_basic = User.where(id: Role.active.where(role: "basic").select(:user_id))
  .where(inactive: [ false, nil ], locked_at: nil)
  .where.not(super_user: true)
  .where.not(id: Role.active.where(role: "super_admin").select(:user_id))
existing = Role.where(role: "member", roleable_type: nil, roleable_id: nil).pluck(:user_id).to_set

rows = []
active_basic.find_each do |user|
  next if existing.include?(user.id)

  rows << { user_id: user.id, role: "member", granted_at: now, created_at: now, updated_at: now }
end

puts "Active basic users: #{active_basic.count}"
puts "Existing member rows: #{existing.size}"
puts "Would grant member: #{rows.size}"

if dry_run
  puts "DRY RUN — nothing written. Set DRY_RUN=false to execute."
else
  Role.insert_all(rows) if rows.any?
  puts "Granted member: #{rows.size}"
end
