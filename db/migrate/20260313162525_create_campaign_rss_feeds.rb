# frozen_string_literal: true

class CreateCampaignRssFeeds < ActiveRecord::Migration[8.0]
  def change
    create_table :campaign_rss_feeds, id: :uuid, default: "gen_random_uuid()" do |t|
      t.references :campaign, null: false, foreign_key: true, type: :uuid
      t.references :rss_feed, null: false, foreign_key: true, type: :uuid

      t.timestamps
    end

    add_index :campaign_rss_feeds, [:campaign_id, :rss_feed_id], unique: true
  end
end
