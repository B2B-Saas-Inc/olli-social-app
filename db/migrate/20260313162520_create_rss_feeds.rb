# frozen_string_literal: true

class CreateRssFeeds < ActiveRecord::Migration[8.0]
  def change
    create_table :rss_feeds, id: :uuid, default: "gen_random_uuid()" do |t|
      t.references :workspace, null: false, foreign_key: true, type: :uuid, index: true
      t.references :creator, null: false, foreign_key: { to_table: :users }, type: :uuid
      t.string :url, null: false
      t.string :name
      t.integer :sync_status, null: false, default: 0
      t.datetime :last_synced_at
      t.string :error_message

      t.timestamps
    end

    add_index :rss_feeds, [:workspace_id, :url], unique: true
  end
end
