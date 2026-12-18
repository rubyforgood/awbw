class CreateFunderLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :funder_links do |t|
      t.references :funder, polymorphic: true, null: false, index: { unique: true }
      t.string :slug, null: false, index: { unique: true }
      t.string :access_code, null: false
      t.references :created_by, type: :integer, foreign_key: { to_table: :users }
      t.references :updated_by, type: :integer, foreign_key: { to_table: :users }
      t.timestamps
    end
  end
end
