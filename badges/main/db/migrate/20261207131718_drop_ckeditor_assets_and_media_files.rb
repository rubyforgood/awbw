class DropCkeditorAssetsAndMediaFiles < ActiveRecord::Migration[8.1]
  def up
    drop_table :ckeditor_assets, if_exists: true
    drop_table :media_files, if_exists: true
  end

  def down
    unless table_exists?(:ckeditor_assets)
      create_table :ckeditor_assets, id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci" do |t|
        t.string :actual_url
        t.integer :assetable_id
        t.string :assetable_type, limit: 30
        t.datetime :created_at, precision: nil, null: false
        t.string :data_content_type
        t.string :data_file_name, null: false
        t.integer :data_file_size
        t.integer :height
        t.string :type, limit: 30
        t.datetime :updated_at, precision: nil, null: false
        t.integer :width
        t.index [ :assetable_type, :assetable_id ], name: "idx_ckeditor_assetable"
        t.index [ :assetable_type, :type, :assetable_id ], name: "idx_ckeditor_assetable_type"
      end
    end

    return if table_exists?(:media_files)

    create_table :media_files, id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci" do |t|
      t.integer :created_by_id
      t.string :file_content_type
      t.string :file_file_name
      t.integer :file_file_size
      t.datetime :file_updated_at, precision: nil
      t.integer :report_id
      t.integer :updated_by_id
      t.integer :workshop_log_id
      t.index [ :created_by_id ], name: "index_media_files_on_created_by_id"
      t.index [ :updated_by_id ], name: "index_media_files_on_updated_by_id"
    end
    add_foreign_key :media_files, :users, column: :created_by_id
    add_foreign_key :media_files, :users, column: :updated_by_id
  end
end
