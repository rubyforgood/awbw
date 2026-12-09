class AddUserForeignKeysToGrants < ActiveRecord::Migration[8.1]
  def up
    change_column :grants, :created_by_id, :integer
    change_column :grants, :updated_by_id, :integer
    add_foreign_key :grants, :users, column: :created_by_id unless foreign_key_exists?(:grants, :users, column: :created_by_id)
    add_foreign_key :grants, :users, column: :updated_by_id unless foreign_key_exists?(:grants, :users, column: :updated_by_id)
  end

  def down
    remove_foreign_key :grants, :users, column: :updated_by_id if foreign_key_exists?(:grants, :users, column: :updated_by_id)
    remove_foreign_key :grants, :users, column: :created_by_id if foreign_key_exists?(:grants, :users, column: :created_by_id)
    change_column :grants, :updated_by_id, :bigint
    change_column :grants, :created_by_id, :bigint
  end
end
