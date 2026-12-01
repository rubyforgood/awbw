# Schema only. scripts/grant_periods/backfill_grant_periods.rb moves each grant's
# money into its first period and re-points scholarships; the old grant money
# columns and scholarships.grant_id are dropped once that has run in production.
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

    add_reference :scholarships, :grant_period, foreign_key: true
  end

  def down
    remove_reference :scholarships, :grant_period, foreign_key: true, index: true if column_exists?(:scholarships, :grant_period_id)
    drop_table :grant_periods, if_exists: true
  end
end
