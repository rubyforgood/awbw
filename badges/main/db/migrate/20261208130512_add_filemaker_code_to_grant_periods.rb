class AddFilemakerCodeToGrantPeriods < ActiveRecord::Migration[8.1]
  def up
    add_column :grant_periods, :filemaker_code, :text unless column_exists?(:grant_periods, :filemaker_code)
  end

  def down
    remove_column :grant_periods, :filemaker_code if column_exists?(:grant_periods, :filemaker_code)
  end
end
