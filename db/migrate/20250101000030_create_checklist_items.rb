# frozen_string_literal: true

class CreateChecklistItems < ActiveRecord::Migration[8.0]
def change
create_table :checklist_items, id: :uuid do |t|
t.references :user, null: false, foreign_key: true, type: :uuid
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :item_key, null: false
t.datetime :completed_at

  t.datetime :created_at, null: false  
end

add_index :checklist_items, [:user_id, :workspace_id, :item_key], unique: true,  
          name: "idx_checklist_items_unique"  
end
end

