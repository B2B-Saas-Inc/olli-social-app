# frozen_string_literal: true

class CreateWorkspaceInvitations < ActiveRecord::Migration[8.0]
def change
create_table :workspace_invitations, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.citext :email, null: false
t.integer :role, null: false, default: 0 # enum: admin, member, influencer, vip
t.string :token, null: false
t.uuid :invited_by_id, null: false
t.datetime :accepted_at
t.datetime :expires_at, null: false

  t.timestamps null: false  
end

add_index :workspace_invitations, :token, unique: true  
add_index :workspace_invitations, [:workspace_id, :email]  
add_index :workspace_invitations, :invited_by_id

add_foreign_key :workspace_invitations, :users, column: :invited_by_id  
end
end

