class AddSharedPeopleToSettings < ActiveRecord::Migration[8.1]
  SHARED_PEOPLE = %i[programs_person trainings_person facilitator_person staff_person].freeze

  def up
    SHARED_PEOPLE.each do |name|
      column = :"#{name}_id"
      add_reference :settings, name unless column_exists?(:settings, column)
      add_foreign_key :settings, :people, column: column, on_delete: :nullify unless foreign_key_exists?(:settings, column: column)
    end
  end

  def down
    SHARED_PEOPLE.each do |name|
      column = :"#{name}_id"
      remove_foreign_key :settings, column: column if foreign_key_exists?(:settings, column: column)
      remove_reference :settings, name if column_exists?(:settings, column)
    end
  end
end
