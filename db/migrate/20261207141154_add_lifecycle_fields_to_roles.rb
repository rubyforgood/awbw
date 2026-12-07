class AddLifecycleFieldsToRoles < ActiveRecord::Migration[8.1]
  def up
    add_column :roles, :granted_at, :datetime
    add_column :roles, :ended_at, :datetime
    add_column :roles, :ended_reason, :string
    add_reference :roles, :ended_by, type: :integer, foreign_key: { to_table: :users }
  end

  def down
    if column_exists?(:roles, :ended_by_id)
      remove_foreign_key :roles, column: :ended_by_id
      remove_reference :roles, :ended_by, type: :integer
    end
    remove_column :roles, :ended_reason, :string if column_exists?(:roles, :ended_reason)
    remove_column :roles, :ended_at, :datetime if column_exists?(:roles, :ended_at)
    remove_column :roles, :granted_at, :datetime if column_exists?(:roles, :granted_at)
  end
end
