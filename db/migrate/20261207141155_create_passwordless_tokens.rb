class CreatePasswordlessTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :passwordless_tokens do |t|
      t.references :user, type: :integer, null: false, foreign_key: true
      t.string :identifier, null: false
      t.string :token_digest, null: false
      t.datetime :timeout_at, null: false
      t.datetime :claimed_at
      t.integer :attempts, null: false, default: 0
      t.string :requested_ip
      t.timestamps
    end

    add_index :passwordless_tokens, :identifier, unique: true
    add_index :passwordless_tokens, [ :user_id, :timeout_at ]
    add_index :passwordless_tokens, :token_digest
  end
end
