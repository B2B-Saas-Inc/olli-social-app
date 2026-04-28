# frozen_string_literal: true

class CreateIcps < ActiveRecord::Migration[8.0]
def change
create_table :icps, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :name, null: false
t.jsonb :criteria, default: {}, null: false
t.uuid :created_by_id, null: false

  t.timestamps null: false  
end

add_index :icps, [:workspace_id, :name]  
add_index :icps, :created_by_id

add_foreign_key :icps, :users, column: :created_by_id  
end
end

