# frozen_string_literal: true

class CreateOAuthTokens < ActiveRecord::Migration[8.0]
def change
create_table :oauth_tokens, id: :uuid do |t|
t.references :user, null: false, foreign_key: true, type: :uuid
t.string :provider, null: false
t.string :uid, null: false
t.text :encrypted_access_token
t.string :encrypted_access_token_iv
t.text :encrypted_refresh_token
t.string :encrypted_refresh_token_iv
t.datetime :expires_at
t.string :scopes

  t.timestamps null: false  
end

add_index :oauth_tokens, [:user_id, :provider], unique: true  
add_index :oauth_tokens, [:provider, :uid], unique: true  
end
end

