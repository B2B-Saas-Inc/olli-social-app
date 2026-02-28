# frozen_string_literal: true

class CreateFeatureFlagOverrides < ActiveRecord::Migration[8.0]
  def change
    create_table :feature_flag_overrides, id: :uuid do |t|
      t.references :workspace, null: false, foreign_key: true, type: :uuid
      t.string :flag_name, null: false
      t.boolean :enabled, null: false, default: true

      t.timestamps
    end

    add_index :feature_flag_overrides, [:workspace_id, :flag_name], unique: true
    add_index :feature_flag_overrides, :flag_name
  end
end
