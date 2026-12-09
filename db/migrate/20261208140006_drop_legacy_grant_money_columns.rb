# Grant money lives on grant_periods and scholarships point at a period.
# Rolling back restores the columns empty.
class DropLegacyGrantMoneyColumns < ActiveRecord::Migration[8.1]
  def up
    remove_foreign_key :scholarships, :grants if foreign_key_exists?(:scholarships, :grants)
    remove_index :scholarships, :grant_id, if_exists: true
    remove_column :scholarships, :grant_id if column_exists?(:scholarships, :grant_id)
    remove_column :grants, :amount_cents if column_exists?(:grants, :amount_cents)
    remove_column :grants, :funds_received_on if column_exists?(:grants, :funds_received_on)
    remove_column :grants, :funds_allocation_deadline if column_exists?(:grants, :funds_allocation_deadline)
  end

  def down
    add_column :grants, :funds_allocation_deadline, :date unless column_exists?(:grants, :funds_allocation_deadline)
    add_column :grants, :funds_received_on, :date unless column_exists?(:grants, :funds_received_on)
    add_column :grants, :amount_cents, :integer, default: 0, null: false unless column_exists?(:grants, :amount_cents)
    add_column :scholarships, :grant_id, :bigint unless column_exists?(:scholarships, :grant_id)
    add_index :scholarships, :grant_id unless index_exists?(:scholarships, :grant_id)
    add_foreign_key :scholarships, :grants unless foreign_key_exists?(:scholarships, :grants)
  end
end
