# frozen_string_literal: true

class CreateDrafts < ActiveRecord::Migration[8.0]
def change
create_table :drafts, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.references :user, null: false, foreign_key: true, type: :uuid
t.text :content, null: false
t.string :platform
t.references :campaign, foreign_key: true, type: :uuid
t.datetime :scheduled_for

  t.timestamps null: false  
end

add_index :drafts, [:workspace_id, :user_id]  
add_index :drafts, :scheduled_for, where: "scheduled_for IS NOT NULL"  
end
end

