class CreateEventDays < ActiveRecord::Migration[8.1]
  def up
    return if table_exists?(:event_days)

    create_table :event_days do |t|
      t.references :event, null: false, foreign_key: true, index: false
      t.integer :day_number, null: false
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.references :created_by, type: :integer, foreign_key: { to_table: :users }
      t.references :updated_by, type: :integer, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :event_days, [ :event_id, :day_number ], unique: true
  end

  def down
    drop_table :event_days, if_exists: true
  end
end
