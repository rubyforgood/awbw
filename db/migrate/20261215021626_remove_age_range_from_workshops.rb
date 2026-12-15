class RemoveAgeRangeFromWorkshops < ActiveRecord::Migration[8.1]
  def up
    remove_column :workshops, :age_range, if_exists: true
    remove_column :workshops, :age_range_spanish, if_exists: true
  end

  def down
    add_column :workshops, :age_range, :text, size: :long unless column_exists?(:workshops, :age_range)
    add_column :workshops, :age_range_spanish, :text, size: :long unless column_exists?(:workshops, :age_range_spanish)
  end
end
