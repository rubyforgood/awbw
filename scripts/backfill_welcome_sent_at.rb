# One-off: stamp welcome_sent_at on past facilitator-training registrations from
# the user-level welcome_instructions date left by the old Devise invite flow.
# Upcoming trainings are left untouched so they still get the new welcome + comp.
#
#   bin/rails runner scripts/backfill_welcome_sent_at.rb
#   DRY_RUN=false bin/rails runner scripts/backfill_welcome_sent_at.rb

dry_run = ENV["DRY_RUN"] != "false"

legacy_by_person = User.where.not(person_id: nil)
  .group(:person_id)
  .maximum(:welcome_instructions_sent_at)
legacy_by_person.compact!

pending = EventRegistration
  .joins(:event)
  .where(events: { facilitator_training: true })
  .where("events.end_date < ?", Date.current)
  .where(welcome_sent_at: nil)

updates = pending.each_with_object({}) do |registration, map|
  at = legacy_by_person[registration.registrant_id]
  map[registration.id] = at if at
end

puts "Past-training registrations missing a welcome stamp: #{pending.count}"
puts "Would stamp: #{updates.size}"

if dry_run
  puts "DRY RUN — nothing written. Set DRY_RUN=false to execute."
else
  updates.each { |id, at| EventRegistration.where(id: id).update_all(welcome_sent_at: at) }
  puts "Stamped: #{updates.size}"
end
