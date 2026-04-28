# frozen_string_literal: true

class CreatePixelConfigs < ActiveRecord::Migration[8.0]
def change
create_table :pixel_configs, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.string :domain, null: false
t.string :pixel_id, null: false
t.boolean :is_active, default: true, null: false

  t.timestamps null: false  
end

add_index :pixel_configs, :pixel_id, unique: true  
add_index :pixel_configs, [:workspace_id, :domain]  
end
end

