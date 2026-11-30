# A grant's money now lives in its periods: each period is one award (amount,
# dates, terms) and scholarships draw from a period. Every existing grant becomes
# a grant with one period holding its old amount, dates and terms.
class CreateGrantPeriods < ActiveRecord::Migration[8.1]
  def up
    create_table :grant_periods do |t|
      t.references :grant, null: false, foreign_key: true
      t.integer :amount_cents, null: false, default: 0
      t.date :starts_on
      t.date :ends_on
      t.date :funds_received_on
      t.date :funds_allocation_deadline
      t.text :eligibility_criteria
      t.text :tasks
      t.references :created_by, type: :integer, foreign_key: { to_table: :users }
      t.references :updated_by, type: :integer, foreign_key: { to_table: :users }
      t.timestamps
    end

    execute <<~SQL.squish
      INSERT INTO grant_periods
        (grant_id, amount_cents, funds_received_on, funds_allocation_deadline, eligibility_criteria, tasks,
         created_by_id, updated_by_id, created_at, updated_at)
      SELECT id, amount_cents, funds_received_on, funds_allocation_deadline, eligibility_criteria, tasks,
             created_by_id, updated_by_id, created_at, updated_at
      FROM grants
    SQL

    add_reference :scholarships, :grant_period, foreign_key: true
    execute <<~SQL.squish
      UPDATE scholarships
      INNER JOIN grant_periods ON grant_periods.grant_id = scholarships.grant_id
      SET scholarships.grant_period_id = grant_periods.id
    SQL

    remove_foreign_key :scholarships, :grants if foreign_key_exists?(:scholarships, :grants)
    remove_reference :scholarships, :grant, index: true
    remove_column :grants, :amount_cents
    remove_column :grants, :funds_received_on
    remove_column :grants, :funds_allocation_deadline
  end

  def down
    add_column :grants, :amount_cents, :integer, null: false, default: 0 unless column_exists?(:grants, :amount_cents)
    add_column :grants, :funds_received_on, :date unless column_exists?(:grants, :funds_received_on)
    add_column :grants, :funds_allocation_deadline, :date unless column_exists?(:grants, :funds_allocation_deadline)
    add_reference :scholarships, :grant, foreign_key: true unless column_exists?(:scholarships, :grant_id)

    if table_exists?(:grant_periods)
      # A grant keeps its latest period's dates and the sum of its periods' money.
      execute <<~SQL.squish
        UPDATE grants
        INNER JOIN (
          SELECT grant_id, SUM(amount_cents) AS total_cents, MAX(funds_received_on) AS received_on,
                 MAX(funds_allocation_deadline) AS deadline
          FROM grant_periods GROUP BY grant_id
        ) periods ON periods.grant_id = grants.id
        SET grants.amount_cents = periods.total_cents,
            grants.funds_received_on = periods.received_on,
            grants.funds_allocation_deadline = periods.deadline
      SQL
      execute <<~SQL.squish
        UPDATE scholarships
        INNER JOIN grant_periods ON grant_periods.id = scholarships.grant_period_id
        SET scholarships.grant_id = grant_periods.grant_id
      SQL
    end

    remove_reference :scholarships, :grant_period, foreign_key: true, index: true if column_exists?(:scholarships, :grant_period_id)
    drop_table :grant_periods, if_exists: true
  end
end
