# One-off: move each grant's money into its first grant period and point its
# scholarships at it. See GrantPeriodBackfill. Run right after the PR #3080 deploy.
#
# Dry-run by default. Set DRY_RUN=false to write changes. Re-running is a no-op.
#   bin/rails runner scripts/grant_periods/backfill_grant_periods.rb
#   DRY_RUN=false bin/rails runner scripts/grant_periods/backfill_grant_periods.rb

dry_run = ENV["DRY_RUN"] != "false"
backfill = GrantPeriodBackfill.new(dry_run:)
abort "The old grant columns are gone — nothing left to backfill." unless backfill.legacy_columns?

results = backfill.call.results
puts "#{results[:periods].size} grants get a first period; #{results[:scholarships_moved]} scholarships move onto them."
results[:periods].each do |row|
  puts "  grant #{row['id']}: #{MoneyFormatter.dollars_from_cents(row['amount_cents'])}, " \
       "received #{row['funds_received_on'] || '—'}, deadline #{row['funds_allocation_deadline'] || '—'}, " \
       "#{row['scholarships']} scholarships"
end
if results[:for_a_look].any?
  puts "", "For a look — grants that already have a period, with scholarships still unlinked:"
  results[:for_a_look].each { |grant_id, count| puts "  grant #{grant_id}: #{count} scholarships" }
end
puts(dry_run ? "\nDRY RUN — nothing written. Set DRY_RUN=false to execute." : "\nDone.")
