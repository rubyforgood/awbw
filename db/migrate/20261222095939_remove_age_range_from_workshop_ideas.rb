class RemoveAgeRangeFromWorkshopIdeas < ActiveRecord::Migration[8.1]
  def up
    remove_column :workshop_ideas, :age_range, if_exists: true
    remove_column :workshop_ideas, :age_range_spanish, if_exists: true
  end

  def down
    add_column :workshop_ideas, :age_range, :text unless column_exists?(:workshop_ideas, :age_range)
    add_column :workshop_ideas, :age_range_spanish, :text unless column_exists?(:workshop_ideas, :age_range_spanish)
  end
end
