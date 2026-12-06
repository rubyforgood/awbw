# Moves each grant's money into a first grant period and points its scholarships
# at it. Reads the old grant columns and scholarships.grant_id with SQL, since the
# models ignore them. A dry run reports what it would write.
class GrantPeriodBackfill
  attr_reader :results

  def initialize(dry_run: true, user: Setting.import_user)
    @dry_run = dry_run
    @user = user
    @connection = ActiveRecord::Base.connection
    @results = { periods: [], scholarships_moved: 0, for_a_look: {} }
  end

  def call
    return self unless legacy_columns?

    grants = grants_without_periods
    unlinked = unlinked_scholarship_counts
    ids = grants.map { |row| row["id"] }
    @results[:periods] = grants.map { |row| row.merge("scholarships" => unlinked.fetch(row["id"], 0)) }
    @results[:scholarships_moved] = unlinked.values_at(*ids).compact.sum
    @results[:for_a_look] = unlinked.except(*ids)
    write(grants, ids) unless @dry_run || grants.empty?
    self
  end

  def legacy_columns?
    @connection.column_exists?(:grants, :amount_cents) && @connection.column_exists?(:scholarships, :grant_id)
  end

  private

  def grants_without_periods
    @connection.select_all(<<~SQL.squish).to_a
      SELECT id, amount_cents, funds_received_on, funds_allocation_deadline, eligibility_criteria, tasks,
             created_by_id, created_at
      FROM grants
      WHERE NOT EXISTS (SELECT 1 FROM grant_periods WHERE grant_periods.grant_id = grants.id)
      ORDER BY id
    SQL
  end

  # { grant_id => count } of scholarships on a grant but on no period yet.
  def unlinked_scholarship_counts
    @connection.select_rows(<<~SQL.squish).to_h
      SELECT grant_id, COUNT(*) FROM scholarships
      WHERE grant_id IS NOT NULL AND grant_period_id IS NULL
      GROUP BY grant_id
    SQL
  end

  def write(grants, ids)
    ActiveRecord::Base.transaction do
      now = Time.current
      GrantPeriod.insert_all!(grants.map { |row| period_attributes(row, now) })
      @results[:scholarships_moved] = @connection.update(<<~SQL.squish)
        UPDATE scholarships
        INNER JOIN grant_periods ON grant_periods.grant_id = scholarships.grant_id
        SET scholarships.grant_period_id = grant_periods.id, scholarships.updated_at = #{@connection.quote(now)}
        WHERE scholarships.grant_period_id IS NULL AND scholarships.grant_id IN (#{ids.map(&:to_i).join(",")})
      SQL
      Ahoy::Tracker.new(user: @user).track(
        "autochange.grant_period", source: "backfill_grant_periods", change: "first_period_created",
        count: grants.size, scholarships_moved: @results[:scholarships_moved], grant_ids: ids,
        left_for_a_look: @results[:for_a_look]
      )
    end
  end

  # Each period keeps its grant's creator and creation time.
  def period_attributes(row, now)
    {
      grant_id: row["id"], amount_cents: row["amount_cents"].to_i,
      funds_received_on: row["funds_received_on"], funds_allocation_deadline: row["funds_allocation_deadline"],
      eligibility_criteria: row["eligibility_criteria"], tasks: row["tasks"],
      created_by_id: row["created_by_id"], updated_by_id: @user&.id,
      created_at: row["created_at"] || now, updated_at: now
    }
  end
end
