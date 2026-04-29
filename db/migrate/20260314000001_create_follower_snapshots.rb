# frozen_string_literal: true

class CreateFollowerSnapshots < ActiveRecord::Migration[8.0]
  def change
    # Drop and recreate if table exists with wrong PK type (bigint instead of uuid)
    if table_exists?(:follower_snapshots)
      pk_type = connection.select_value("SELECT data_type FROM information_schema.columns WHERE table_name = 'follower_snapshots' AND column_name = 'id'")
      drop_table :follower_snapshots if pk_type != 'uuid'
    end

    unless table_exists?(:follower_snapshots)
      create_table :follower_snapshots, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
        t.references :integration, null: false, foreign_key: true, type: :uuid, index: true
        t.string :platform, null: false, default: "linkedin"
        t.date :snapshot_date, null: false
        t.integer :follower_count, null: false, default: 0
        t.integer :connection_count
        t.jsonb :metadata, null: false, default: {}

        t.timestamps
      end
    end

    unless index_exists?(:follower_snapshots, [:integration_id, :snapshot_date])
      add_index :follower_snapshots, [:integration_id, :snapshot_date], unique: true
    end
    unless index_exists?(:follower_snapshots, [:workspace_id, :platform, :snapshot_date])
      add_index :follower_snapshots, [:workspace_id, :platform, :snapshot_date]
    end
  end
end
