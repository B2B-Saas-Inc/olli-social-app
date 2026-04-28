# frozen_string_literal: true

class CreateIntegrations < ActiveRecord::Migration[8.0]
def change
create_table :integrations, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.references :user, null: false, foreign_key: true, type: :uuid
t.string :platform, null: false
t.string :integration_type
t.integer :status, null: false, default: 0 # enum: active, inactive, error, pending
t.text :encrypted_access_token
t.string :encrypted_access_token_iv
t.text :encrypted_refresh_token
t.string :encrypted_refresh_token_iv
t.datetime :token_expires_at
t.text :scopes, array: true, default: []
t.jsonb :platform_settings, default: {}, null: false
t.datetime :connected_at
t.datetime :last_sync_at

  t.timestamps null: false  
end

add_index :integrations, [:workspace_id, :platform]  
add_index :integrations, [:user_id, :platform]  
add_index :integrations, :status  
end
end

