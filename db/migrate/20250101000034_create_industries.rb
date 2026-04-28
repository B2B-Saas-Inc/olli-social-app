# frozen_string_literal: true

class CreateIndustries < ActiveRecord::Migration[8.0]
def change
create_table :industries, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :name, null: false
t.uuid :created_by_id, null: false

  t.datetime :created_at, null: false  
end

add_index :industries, [:workspace_id, :name], unique: true  
add_index :industries, :created_by_id

add_foreign_key :industries, :users, column: :created_by_id  
end
end

