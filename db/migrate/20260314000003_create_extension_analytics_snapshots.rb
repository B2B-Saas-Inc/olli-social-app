# frozen_string_literal: true

class CreateExtensionAnalyticsSnapshots < ActiveRecord::Migration[8.0]
  def change
    create_table :extension_analytics_snapshots do |t|
      t.references :user, null: false, foreign_key: true, index: true
      t.references :workspace, null: false, foreign_key: true, index: true
      t.references :extension_token, null: false, foreign_key: true, index: true
      t.string :snapshot_type, null: false
      # Types: profile_views, search_appearances, ssi_score, post_impressions,
      #        audience_demographics, follower_growth
      t.jsonb :data, null: false, default: {}
      t.datetime :collected_at, null: false
      t.string :linkedin_page_url
      t.string :extension_version

      t.timestamps
    end

    add_index :extension_analytics_snapshots, [:user_id, :snapshot_type, :collected_at]
    add_index :extension_analytics_snapshots, [:workspace_id, :snapshot_type]
  end
end
