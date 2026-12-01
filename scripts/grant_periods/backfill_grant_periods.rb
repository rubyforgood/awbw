# Move each grant's money into its first grant period and point its scholarships at that period.
# Needs the CreateGrantPeriods migration deployed (PR #3080). Run it right after the deploy.
#
# Rails console — paste this whole block at once.
# 1. Paste as-is (DRY_RUN = true) and read the report — nothing is written.
# 2. Change DRY_RUN to false and paste again. One transaction. Re-running is a no-op.
#
# Reads the old columns with SQL (the models ignore them): grants.amount_cents,
# funds_received_on, funds_allocation_deadline and scholarships.grant_id.
# - A grant with no period gets one holding its amount, dates, eligibility and tasks.
# - A scholarship with a grant_id but no period moves to its grant's backfilled period.
# - A grant that already has a period (added by hand since the deploy) is left alone and
#   its unlinked scholarships are listed for a look, never guessed.
# Inserts without callbacks so each period keeps its grant's created_by/created_at; one
# autochange.grant_period summary event records what moved.
eval(<<~'BACKFILL_GRANT_PERIODS', TOPLEVEL_BINDING)
  DRY_RUN = true
  SOURCE = "backfill_grant_periods"

  user = Setting.import_user or raise "Pick an import user in App settings (Default people) first."
  connection = ActiveRecord::Base.connection
  columns = connection.columns(:grants).map(&:name)
  raise "grants.amount_cents is gone — nothing left to backfill." unless columns.include?("amount_cents")

  legacy = connection.select_all(<<~SQL.squish).to_a
    SELECT id, amount_cents, funds_received_on, funds_allocation_deadline, eligibility_criteria, tasks,
           created_by_id, created_at
    FROM grants
    WHERE NOT EXISTS (SELECT 1 FROM grant_periods WHERE grant_periods.grant_id = grants.id)
    ORDER BY id
  SQL
  unlinked = connection.select_rows(<<~SQL.squish).to_h { |grant_id, count| [ grant_id, count ] }
    SELECT grant_id, COUNT(*) FROM scholarships
    WHERE grant_id IS NOT NULL AND grant_period_id IS NULL
    GROUP BY grant_id
  SQL
  backfilled_ids = legacy.map { |row| row["id"] }
  for_a_look = unlinked.except(*backfilled_ids)

  lines = [ "#{legacy.size} grants get a first period; #{unlinked.values_at(*backfilled_ids).compact.sum} scholarships move onto them." ]
  legacy.each do |row|
    lines << "  grant #{row['id']}: #{MoneyFormatter.dollars_from_cents(row['amount_cents'])}, " \
             "received #{row['funds_received_on'] || '—'}, deadline #{row['funds_allocation_deadline'] || '—'}, " \
             "#{unlinked.fetch(row['id'], 0)} scholarships"
  end
  if for_a_look.any?
    lines << "" << "For a look — grants that already have a period, with scholarships still unlinked:"
    for_a_look.each { |grant_id, count| lines << "  grant #{grant_id}: #{count} scholarships" }
  end

  if !DRY_RUN && legacy.any?
    ActiveRecord::Base.transaction do
      now = Time.current
      GrantPeriod.insert_all!(legacy.map do |row|
        {
          grant_id: row["id"], amount_cents: row["amount_cents"].to_i,
          funds_received_on: row["funds_received_on"], funds_allocation_deadline: row["funds_allocation_deadline"],
          eligibility_criteria: row["eligibility_criteria"], tasks: row["tasks"],
          created_by_id: row["created_by_id"], updated_by_id: user.id,
          created_at: row["created_at"] || now, updated_at: now
        }
      end)
      moved = connection.update(<<~SQL.squish)
        UPDATE scholarships
        INNER JOIN grant_periods ON grant_periods.grant_id = scholarships.grant_id
        SET scholarships.grant_period_id = grant_periods.id, scholarships.updated_at = #{connection.quote(now)}
        WHERE scholarships.grant_period_id IS NULL
          AND scholarships.grant_id IN (#{backfilled_ids.join(',')})
      SQL
      Ahoy::Tracker.new(user:).track(
        "autochange.grant_period", source: SOURCE, reason: "grant_money_moved_to_periods",
        change: "first_period_created", count: legacy.size, scholarships_moved: moved,
        grant_ids: backfilled_ids, left_for_a_look: for_a_look
      )
      lines << "" << "Created #{legacy.size} periods; moved #{moved} scholarships."
    end
  end

  puts lines, "", (DRY_RUN ? "Dry run — nothing written. Set DRY_RUN = false to apply." : "Done.")
BACKFILL_GRANT_PERIODS
