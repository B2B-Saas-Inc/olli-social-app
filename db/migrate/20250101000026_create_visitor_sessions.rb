# frozen_string_literal: true

class CreateVisitorSessions < ActiveRecord::Migration[8.0]
def change
create_table :visitor_sessions, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :visitor_id, null: false
t.string :email
t.string :company
t.string :linkedin_url
t.integer :page_view_count, default: 0, null: false
t.datetime :first_seen_at
t.datetime :last_seen_at
t.datetime :enriched_at

  t.timestamps null: false  
end

add_index :visitor_sessions, [:workspace_id, :visitor_id], unique: true  
add_index :visitor_sessions, [:workspace_id, :last_seen_at]  
add_index :visitor_sessions, :email, where: "email IS NOT NULL"  
end
end

