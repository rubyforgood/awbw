class RemoveUnconfirmedEmailFromUsers < ActiveRecord::Migration[8.1]
  def up
    remove_column :users, :unconfirmed_email, :string
  end

  def down
    add_column :users, :unconfirmed_email, :string
  end
end
