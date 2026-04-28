# frozen_string_literal: true

class CreateEmailConfirmationTokens < ActiveRecord::Migration[8.0]
def change
create_table :email_confirmation_tokens, id: :uuid do |t|
t.references :user, null: false, foreign_key: true, type: :uuid
t.string :token, null: false
t.datetime :expires_at, null: false
t.datetime :used_at

  t.datetime :created_at, null: false  
end

add_index :email_confirmation_tokens, :token, unique: true  
end
end

