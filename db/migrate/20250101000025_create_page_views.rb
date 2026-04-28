# frozen_string_literal: true

class CreatePageViews < ActiveRecord::Migration[8.0]
def change
create_table :page_views, id: :uuid do |t|
t.string :pixel_id, null: false
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :visitor_id, null: false
t.string :url, null: false
t.string :referrer
t.string :user_agent
t.string :ip_address

  t.datetime :created_at, null: false  
end

add_index :page_views, [:workspace_id, :created_at]  
add_index :page_views, :pixel_id  
add_index :page_views, :visitor_id  
end
end

