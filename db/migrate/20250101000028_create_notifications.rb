# frozen_string_literal: true

class CreateNotifications < ActiveRecord::Migration[8.0]
def change
create_table :notifications, id: :uuid do |t|
t.references :user, null: false, foreign_key: true, type: :uuid
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :notification_type, null: false
t.string :title, null: false
t.text :body
t.datetime :read_at
t.jsonb :data, default: {}, null: false

  t.timestamps null: false  
end

add_index :notifications, [:user_id, :workspace_id, :read_at]  
add_index :notifications, [:user_id, :created_at]  
end
end

