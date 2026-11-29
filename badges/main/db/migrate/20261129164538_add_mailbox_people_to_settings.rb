class AddMailboxPeopleToSettings < ActiveRecord::Migration[8.1]
  MAILBOX_PEOPLE = %i[info_email_person no_reply_email_person reply_to_email_person].freeze

  def up
    MAILBOX_PEOPLE.each do |name|
      column = :"#{name}_id"
      add_reference :settings, name unless column_exists?(:settings, column)
      add_foreign_key :settings, :people, column: column, on_delete: :nullify unless foreign_key_exists?(:settings, column: column)
    end
  end

  def down
    MAILBOX_PEOPLE.each do |name|
      column = :"#{name}_id"
      remove_foreign_key :settings, column: column if foreign_key_exists?(:settings, column: column)
      remove_reference :settings, name if column_exists?(:settings, column)
    end
  end
end
