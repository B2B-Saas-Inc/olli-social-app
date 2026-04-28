# frozen_string_literal: true

class CreateAssets < ActiveRecord::Migration[8.0]
def change
create_table :assets, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.uuid :uploaded_by_id, null: false
t.integer :asset_type, null: false, default: 0 # enum: image, video, link, quote, document
t.string :name, null: false
t.string :url
t.string :thumbnail_url
t.string :file_format
t.bigint :file_size_bytes
t.text :tags, array: true, default: []

  t.timestamps null: false  
end

add_index :assets, [:workspace_id, :asset_type]  
add_index :assets, :uploaded_by_id  
add_index :assets, :tags, using: :gin

add_foreign_key :assets, :users, column: :uploaded_by_id  
end
end

