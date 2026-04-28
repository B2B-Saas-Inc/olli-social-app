# frozen_string_literal: true

class CreateDomainVerifications < ActiveRecord::Migration[8.0]
def change
create_table :domain_verifications, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid, index: false
t.string :domain, null: false
t.string :verification_token, null: false
t.datetime :verified_at

  t.timestamps null: false  
end

add_index :domain_verifications, :workspace_id, unique: true  
add_index :domain_verifications, :verification_token, unique: true  
end
end

