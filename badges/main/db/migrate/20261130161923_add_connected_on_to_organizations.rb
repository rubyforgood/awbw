class AddConnectedOnToOrganizations < ActiveRecord::Migration[8.1]
  def up
    add_column :organizations, :connected_on, :date unless column_exists?(:organizations, :connected_on)
  end

  def down
    remove_column :organizations, :connected_on if column_exists?(:organizations, :connected_on)
  end
end
