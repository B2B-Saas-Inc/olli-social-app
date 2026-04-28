# frozen_string_literal: true

class CreateCampaigns < ActiveRecord::Migration[8.0]
def change
create_table :campaigns, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :title, null: false
t.text :description
t.integer :purpose, null: false, default: 0 # enum: awareness, conversion, engagement, other
t.integer :status, null: false, default: 0 # enum: draft, active, completed, archived
t.uuid :created_by_id, null: false
t.references :team, foreign_key: true, type: :uuid
t.date :start_date
t.date :end_date

  t.timestamps null: false  
end

add_index :campaigns, [:workspace_id, :status]  
add_index :campaigns, :created_by_id

add_foreign_key :campaigns, :users, column: :created_by_id  
end
end

