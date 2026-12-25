class ReplaceRoleUniqueIndex < ActiveRecord::Migration[8.1]
  def up
    remove_index :roles, name: "index_roles_on_user_role_and_roleable"
    add_index :roles, [ :user_id, :role, :roleable_type, :roleable_id ],
              name: "index_roles_on_user_role_and_roleable"
  end

  def down
    remove_index :roles, name: "index_roles_on_user_role_and_roleable"
    add_index :roles, [ :user_id, :role, :roleable_type, :roleable_id ],
              name: "index_roles_on_user_role_and_roleable",
              unique: true
  end
end
