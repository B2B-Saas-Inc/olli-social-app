# frozen_string_literal: true

class CreateFeatureUsages < ActiveRecord::Migration[8.0]
def change
create_table :feature_usages, id: :uuid do |t|
t.references :workspace, null: false, foreign_key: true, type: :uuid
t.references :user, foreign_key: true, type: :uuid
t.string :feature, null: false
t.integer :count, default: 0, null: false
t.string :period, null: false # e.g. "2025-07"

  t.timestamps null: false  
end

add_index :feature_usages, [:workspace_id, :user_id, :feature, :period],  
          unique: true, name: "idx_feature_usages_unique"  
end
end

