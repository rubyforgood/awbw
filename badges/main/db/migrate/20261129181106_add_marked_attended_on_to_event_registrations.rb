class AddMarkedAttendedOnToEventRegistrations < ActiveRecord::Migration[8.1]
  def up
    add_column :event_registrations, :marked_attended_on, :date unless column_exists?(:event_registrations, :marked_attended_on)
  end

  def down
    remove_column :event_registrations, :marked_attended_on if column_exists?(:event_registrations, :marked_attended_on)
  end
end
