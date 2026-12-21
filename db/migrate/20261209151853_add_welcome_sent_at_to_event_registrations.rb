class AddWelcomeSentAtToEventRegistrations < ActiveRecord::Migration[8.1]
  def change
    add_column :event_registrations, :welcome_sent_at, :datetime
  end
end
