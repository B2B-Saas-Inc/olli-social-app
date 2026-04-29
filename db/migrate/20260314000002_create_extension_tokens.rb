# frozen_string_literal: true

class CreateExtensionTokens < ActiveRecord::Migration[8.0]
  def change
    unless table_exists?(:extension_tokens)
      create_table :extension_tokens, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :user, null: false, foreign_key: true, type: :uuid, index: true
        t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
        t.string :token, null: false
        t.datetime :expires_at, null: false
        t.datetime :last_used_at
        t.string :extension_version
        t.jsonb :metadata, null: false, default: {}

        t.timestamps
      end
    end

    unless index_exists?(:extension_tokens, :token)
      add_index :extension_tokens, :token, unique: true
    end
    unless index_exists?(:extension_tokens, [:user_id, :expires_at])
      add_index :extension_tokens, [:user_id, :expires_at]
    end
  end
end
