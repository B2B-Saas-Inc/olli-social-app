# frozen_string_literal: true

class CreateFollowerSnapshots < ActiveRecord::Migration[8.0]
  def change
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
    # Explicit short name: the auto-generated name (71 chars) exceeds
    # PostgreSQL's 63-character identifier limit and Rails 8 now validates
    # this client-side before the migration is sent to the database.
    unless index_exists?(:follower_snapshots, [:workspace_id, :platform, :snapshot_date], name: "idx_follower_snapshots_on_workspace_platform_date")
      add_index :follower_snapshots, [:workspace_id, :platform, :snapshot_date],
                name: "idx_follower_snapshots_on_workspace_platform_date"
    end
  end
end
