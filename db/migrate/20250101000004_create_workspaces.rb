# frozen_string_literal: true

class CreateWorkspaces < ActiveRecord::Migration[8.0]
def change
create_table :workspaces, id: :uuid do |t|
t.string :name, null: false
t.citext :slug, null: false
t.string :logo_url
t.text :description
t.string :domain
t.boolean :domain_verified, default: false, null: false
t.datetime :domain_verified_at
t.uuid :owner_id, null: false
t.integer :health_score
t.datetime :suspended_at
t.uuid :suspended_by
t.string :suspension_reason
t.jsonb :settings, default: {}, null: false

  t.timestamps null: false  
end

add_index :workspaces, :slug, unique: true  
add_index :workspaces, :owner_id  
add_index :workspaces, :domain, unique: true, where: "domain IS NOT NULL"  
add_index :workspaces, :suspended_at, where: "suspended_at IS NOT NULL"

add_foreign_key :workspaces, :users, column: :owner_id  
end
end

