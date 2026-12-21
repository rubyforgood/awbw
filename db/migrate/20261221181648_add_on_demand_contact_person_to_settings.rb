class AddOnDemandContactPersonToSettings < ActiveRecord::Migration[8.1]
  def up
    add_reference :settings, :on_demand_contact_person unless column_exists?(:settings, :on_demand_contact_person_id)
    return if foreign_key_exists?(:settings, column: :on_demand_contact_person_id)

    add_foreign_key :settings, :people, column: :on_demand_contact_person_id, on_delete: :nullify
  end

  def down
    if foreign_key_exists?(:settings, column: :on_demand_contact_person_id)
      remove_foreign_key :settings, column: :on_demand_contact_person_id
    end
    remove_reference :settings, :on_demand_contact_person if column_exists?(:settings, :on_demand_contact_person_id)
  end
end
