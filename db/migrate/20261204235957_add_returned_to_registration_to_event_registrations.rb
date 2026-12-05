class AddReturnedToRegistrationToEventRegistrations < ActiveRecord::Migration[8.1]
  def up
    add_reference :event_registrations, :returned_to_registration,
      foreign_key: { to_table: :event_registrations, on_delete: :nullify }, index: true
  end

  def down
    remove_foreign_key :event_registrations, column: :returned_to_registration_id, if_exists: true
    remove_reference :event_registrations, :returned_to_registration, index: true, if_exists: true
  end
end
