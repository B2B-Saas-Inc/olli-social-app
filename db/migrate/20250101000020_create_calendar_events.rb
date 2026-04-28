# frozen_string_literal: true

class CreateCalendarEvents < ActiveRecord::Migration[8.0]
def change
create_table :calendar_events, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.references :user, null: false, foreign_key: true, type: :uuid
t.string :title, null: false
t.text :content
t.string :platform
t.datetime :scheduled_for, null: false
t.integer :status, null: false, default: 0 # enum: scheduled, published, failed
t.references :campaign, foreign_key: true, type: :uuid

  t.timestamps null: false  
end

add_index :calendar_events, [:workspace_id, :scheduled_for]  
add_index :calendar_events, [:workspace_id, :status]  
end
end

