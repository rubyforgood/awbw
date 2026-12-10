class AddPermissionGivenToWorkshopIdeas < ActiveRecord::Migration[8.1]
  def up
    add_column :workshop_ideas, :permission_given, :boolean unless column_exists?(:workshop_ideas, :permission_given)
  end

  def down
    remove_column :workshop_ideas, :permission_given, if_exists: true
  end
end
