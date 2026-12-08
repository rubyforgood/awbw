class AddFilemakerCodeToGrantsAndGrantPeriods < ActiveRecord::Migration[8.1]
  def up
    add_column :grants, :filemaker_code, :text unless column_exists?(:grants, :filemaker_code)
    add_column :grant_periods, :filemaker_code, :text unless column_exists?(:grant_periods, :filemaker_code)
  end

  def down
    remove_column :grant_periods, :filemaker_code if column_exists?(:grant_periods, :filemaker_code)
    remove_column :grants, :filemaker_code if column_exists?(:grants, :filemaker_code)
  end
end
