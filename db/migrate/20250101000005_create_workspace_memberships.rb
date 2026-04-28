# frozen_string_literal: true

class CreateWorkspaceMemberships < ActiveRecord::Migration[8.0]
def change
create_table :workspace_memberships, id: :uuid do |t|
t.references :user, null: false, foreign_key: true, type: :uuid
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.integer :role, null: false, default: 0 # enum: admin, member, influencer, vip
t.integer :status, null: false, default: 0 # enum: active, inactive, pending
t.uuid :invited_by_id
t.datetime :joined_at

  t.timestamps null: false  
end

add_index :workspace_memberships, [:user_id, :workspace_id], unique: true  
add_index :workspace_memberships, :invited_by_id  
add_index :workspace_memberships, :role  
add_index :workspace_memberships, :status

add_foreign_key :workspace_memberships, :users, column: :invited_by_id, on_delete: :nullify  
end
end

