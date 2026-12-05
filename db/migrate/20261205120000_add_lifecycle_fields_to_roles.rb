class AddLifecycleFieldsToRoles < ActiveRecord::Migration[8.1]
  def change
    add_column :roles, :granted_at, :datetime, precision: 6 unless column_exists?(:roles, :granted_at)
    add_column :roles, :ended_at, :datetime, precision: 6 unless column_exists?(:roles, :ended_at)
    add_column :roles, :ended_reason, :string unless column_exists?(:roles, :ended_reason)
    unless column_exists?(:roles, :ended_by_id)
      add_reference :roles, :ended_by, type: :integer, foreign_key: { to_table: :users }
    end
  end
end
