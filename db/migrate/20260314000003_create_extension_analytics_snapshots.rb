# frozen_string_literal: true

class CreateExtensionAnalyticsSnapshots < ActiveRecord::Migration[8.0]
  def change
    unless table_exists?(:extension_analytics_snapshots)
      create_table :extension_analytics_snapshots, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
        t.references :user, null: false, foreign_key: true, type: :uuid, index: true
        t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
        t.references :extension_token, null: false, foreign_key: true, type: :uuid, index: true
        t.string :snapshot_type, null: false
        t.jsonb :data, null: false, default: {}
        t.datetime :collected_at, null: false
        t.string :linkedin_page_url
        t.string :extension_version

        t.timestamps
      end
    end

    unless index_exists?(:extension_analytics_snapshots, [:user_id, :snapshot_type, :collected_at], name: "idx_ext_analytics_user_type_collected")
      add_index :extension_analytics_snapshots, [:user_id, :snapshot_type, :collected_at],
                name: "idx_ext_analytics_user_type_collected"
    end
    unless index_exists?(:extension_analytics_snapshots, [:workspace_id, :snapshot_type], name: "idx_ext_analytics_workspace_type")
      add_index :extension_analytics_snapshots, [:workspace_id, :snapshot_type],
                name: "idx_ext_analytics_workspace_type"
    end
  end
end
