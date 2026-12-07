class AddInviteOnlyToEvents < ActiveRecord::Migration[8.1]
  def up
    add_column :events, :invite_only, :boolean, default: false, null: false unless column_exists?(:events, :invite_only)
    add_column :events, :invite_token, :string unless column_exists?(:events, :invite_token)
    add_index :events, :invite_token, unique: true unless index_exists?(:events, :invite_token)
  end

  def down
    remove_index :events, :invite_token, if_exists: true
    remove_column :events, :invite_token, if_exists: true
    remove_column :events, :invite_only, if_exists: true
  end
end
