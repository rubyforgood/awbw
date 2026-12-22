class DropRedundantFormBuilderIdFromForms < ActiveRecord::Migration[8.1]
  def up
    remove_foreign_key :forms, :form_builders, if_exists: true
    remove_index :forms, name: "index_forms_on_form_builder_id", if_exists: true
    remove_column :forms, :form_builder_id, if_exists: true
  end

  def down
    add_column :forms, :form_builder_id, :integer unless column_exists?(:forms, :form_builder_id)
    add_index :forms, :form_builder_id, name: "index_forms_on_form_builder_id" unless index_exists?(:forms, :form_builder_id, name: "index_forms_on_form_builder_id")
    add_foreign_key :forms, :form_builders unless foreign_key_exists?(:forms, :form_builders)
  end
end
