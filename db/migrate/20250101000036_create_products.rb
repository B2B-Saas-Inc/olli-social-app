# frozen_string_literal: true

class CreateProducts < ActiveRecord::Migration[8.0]
def change
create_table :products, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :name, null: false
t.text :description
t.uuid :created_by_id, null: false

  t.timestamps null: false  
end

add_index :products, [:workspace_id, :name]  
add_index :products, :created_by_id

add_foreign_key :products, :users, column: :created_by_id  
end
end

