class AddDeceasedToPeople < ActiveRecord::Migration[8.1]
  def up
    add_column :people, :deceased, :boolean, default: false, null: false unless column_exists?(:people, :deceased)
    add_column :people, :deceased_on, :date unless column_exists?(:people, :deceased_on)
  end

  def down
    remove_column :people, :deceased_on, if_exists: true
    remove_column :people, :deceased, if_exists: true
  end
end
