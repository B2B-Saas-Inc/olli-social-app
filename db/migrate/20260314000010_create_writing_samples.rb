# frozen_string_literal: true

class CreateWritingSamples < ActiveRecord::Migration[8.1]
  def change
    create_table :writing_samples, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.references :user, null: false, type: :uuid, foreign_key: true
      t.references :workspace, null: false, type: :uuid, foreign_key: true
      t.string :title, null: false
      t.text :content, null: false
      t.string :platform
      t.timestamps
    end

    add_index :writing_samples, [:user_id, :workspace_id]
  end
end
