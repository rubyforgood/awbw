class AddAuthorToVideoRecordings < ActiveRecord::Migration[8.1]
  def up
    add_reference :video_recordings, :author, foreign_key: { to_table: :people }, index: true, null: true unless column_exists?(:video_recordings, :author_id)
    add_column :video_recordings, :author_credit_preference, :string unless column_exists?(:video_recordings, :author_credit_preference)
  end

  def down
    remove_column :video_recordings, :author_credit_preference, if_exists: true
    remove_reference :video_recordings, :author, foreign_key: { to_table: :people }, if_exists: true
  end
end
