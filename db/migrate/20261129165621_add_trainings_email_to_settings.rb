class AddTrainingsEmailToSettings < ActiveRecord::Migration[8.1]
  def up
    add_column :settings, :trainings_email, :string unless column_exists?(:settings, :trainings_email)
  end

  def down
    remove_column :settings, :trainings_email if column_exists?(:settings, :trainings_email)
  end
end
