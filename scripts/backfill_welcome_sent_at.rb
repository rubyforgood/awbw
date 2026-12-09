# One-off: set welcome_sent_at on registrations welcomed before the column
# existed, from their welcome_instructions notifications. Idempotent.
#
#   bin/rails runner scripts/backfill_welcome_sent_at.rb
#   DRY_RUN=false bin/rails runner scripts/backfill_welcome_sent_at.rb

dry_run = ENV["DRY_RUN"] != "false"

sent_at_by_registration = Notification
  .where(noticeable_type: "EventRegistration", kind: "welcome_instructions")
  .group(:noticeable_id)
  .maximum(:created_at)

pending = EventRegistration
  .where(id: sent_at_by_registration.keys)
  .where(welcome_sent_at: nil)
pending_count = pending.count

puts "Registrations with a welcome notification: #{sent_at_by_registration.size}"
puts "Missing welcome_sent_at: #{pending_count}"

if dry_run
  puts "DRY RUN — nothing written. Set DRY_RUN=false to execute."
else
  pending.find_each do |registration|
    registration.update_column(:welcome_sent_at, sent_at_by_registration[registration.id])
  end
  puts "Backfilled: #{pending_count}"
end
