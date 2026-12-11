class AddHideCeDeadlinesToNotifications < ActiveRecord::Migration[8.1]
  def up
    add_column :notifications, :hide_ce_deadlines, :boolean, default: false, null: false
  end

  def down
    remove_column :notifications, :hide_ce_deadlines, if_exists: true
  end
end
