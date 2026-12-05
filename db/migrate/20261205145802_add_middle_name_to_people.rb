class AddMiddleNameToPeople < ActiveRecord::Migration[8.1]
  def up
    add_column :people, :middle_name, :string
  end

  def down
    remove_column :people, :middle_name, if_exists: true
  end
end
