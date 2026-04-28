# frozen_string_literal: true

class CreateTeams < ActiveRecord::Migration[8.0]
def change
create_table :teams, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :name, null: false
t.uuid :created_by_id, null: false

  t.timestamps null: false  
end

add_index :teams, [:workspace_id, :name], unique: true  
add_index :teams, :created_by_id

add_foreign_key :teams, :users, column: :created_by_id  
end
end

