# frozen_string_literal: true

# OAuth for AI agents (Claude, ChatGPT and other MCP clients): the apps that
# registered themselves, the one-time codes a person's consent produces, and
# the tokens those codes are exchanged for. Only digests of codes and tokens
# are stored. Guarded, because production's schema can differ from db/schema.rb.
class CreateAgentOAuth < ActiveRecord::Migration[8.1]
  def up
    unless table_exists?(:agent_oauth_clients)
      create_table :agent_oauth_clients, id: :uuid do |t|
        t.string :name, null: false
        t.text :redirect_uris, array: true, null: false, default: []
        t.string :client_uri
        t.string :logo_uri
        t.timestamps
      end
    end

    unless table_exists?(:agent_oauth_codes)
      create_table :agent_oauth_codes, id: :uuid do |t|
        t.uuid :agent_oauth_client_id, null: false
        t.uuid :user_id, null: false
        t.string :code_digest, null: false
        t.string :redirect_uri, null: false
        t.string :code_challenge, null: false
        t.string :resource
        t.datetime :expires_at, null: false
        t.datetime :used_at
        t.timestamps
      end
      add_index :agent_oauth_codes, :code_digest, unique: true
      add_index :agent_oauth_codes, :agent_oauth_client_id
      add_index :agent_oauth_codes, :user_id
      add_foreign_key :agent_oauth_codes, :agent_oauth_clients, on_delete: :cascade
      add_foreign_key :agent_oauth_codes, :users, on_delete: :cascade
    end

    return if table_exists?(:agent_oauth_tokens)

    create_table :agent_oauth_tokens, id: :uuid do |t|
      t.uuid :agent_oauth_client_id, null: false
      t.uuid :user_id, null: false
      # One per consent. Refreshing keeps it, so a whole connection can be revoked.
      t.uuid :grant_id, null: false
      t.string :access_token_digest, null: false
      t.string :refresh_token_digest, null: false
      t.string :resource
      t.datetime :expires_at, null: false
      t.datetime :refresh_expires_at, null: false
      t.datetime :revoked_at
      t.datetime :last_used_at
      t.timestamps
    end
    add_index :agent_oauth_tokens, :access_token_digest, unique: true
    add_index :agent_oauth_tokens, :refresh_token_digest, unique: true
    add_index :agent_oauth_tokens, :grant_id
    add_index :agent_oauth_tokens, :agent_oauth_client_id
    add_index :agent_oauth_tokens, %i[user_id revoked_at]
    add_foreign_key :agent_oauth_tokens, :agent_oauth_clients, on_delete: :cascade
    add_foreign_key :agent_oauth_tokens, :users, on_delete: :cascade
  end

  def down
    drop_table :agent_oauth_tokens, if_exists: true
    drop_table :agent_oauth_codes, if_exists: true
    drop_table :agent_oauth_clients, if_exists: true
  end
end
