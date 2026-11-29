class MoveExternalPayerToSettings < ActiveRecord::Migration[8.1]
  def up
    add_reference :settings, :external_payer_person unless column_exists?(:settings, :external_payer_person_id)
    unless foreign_key_exists?(:settings, column: :external_payer_person_id)
      add_foreign_key :settings, :people, column: :external_payer_person_id, on_delete: :nullify
    end
    remove_index :people, :external_payer, if_exists: true
    remove_column :people, :external_payer if column_exists?(:people, :external_payer)
  end

  def down
    add_column :people, :external_payer, :boolean unless column_exists?(:people, :external_payer)
    add_index :people, :external_payer, unique: true unless index_exists?(:people, :external_payer)
    remove_foreign_key :settings, column: :external_payer_person_id if foreign_key_exists?(:settings, column: :external_payer_person_id)
    remove_reference :settings, :external_payer_person if column_exists?(:settings, :external_payer_person_id)
  end
end
