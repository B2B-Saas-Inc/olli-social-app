# frozen_string_literal: true

class CreateRssFeedItems < ActiveRecord::Migration[8.0]
  def change
    create_table :rss_feed_items, id: :uuid, default: "gen_random_uuid()" do |t|
      t.references :rss_feed, null: false, foreign_key: true, type: :uuid, index: true
      t.references :workspace, null: false, foreign_key: true, type: :uuid, index: false
      t.references :asset, foreign_key: true, type: :uuid, null: true
      t.string :guid, null: false
      t.string :url, null: false
      t.string :title
      t.text :description
      t.string :og_image_url
      t.datetime :og_fetched_at
      t.datetime :published_at

      t.timestamps
    end

    add_index :rss_feed_items, [:rss_feed_id, :guid], unique: true
    add_index :rss_feed_items, [:workspace_id, :published_at]
  end
end
