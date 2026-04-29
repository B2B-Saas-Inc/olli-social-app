# frozen_string_literal: true

class CreateWritingSamples < ActiveRecord::Migration[8.1]
  def change
    # Drop and recreate if table exists with wrong PK type (bigint instead of uuid)
    if table_exists?(:writing_samples)
      pk_type = connection.select_value("SELECT data_type FROM information_schema.columns WHERE table_name = 'writing_samples' AND column_name = 'id'")
      drop_table :writing_samples if pk_type != 'uuid'
    end

    unless table_exists?(:writing_samples)
      create_table :writing_samples, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :user, null: false, type: :uuid, foreign_key: true
        t.references :workspace, null: false, type: :uuid, foreign_key: true
        t.string :title, null: false
        t.text :content, null: false
        t.string :platform
        t.timestamps
      end
    end

    unless index_exists?(:writing_samples, [:user_id, :workspace_id])
      add_index :writing_samples, [:user_id, :workspace_id]
    end
  end
end
