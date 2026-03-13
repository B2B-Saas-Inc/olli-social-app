# frozen_string_literal: true

class AddRssFeedIdIndexToCampaignRssFeeds < ActiveRecord::Migration[8.0]
  def change
    add_index :campaign_rss_feeds, :rss_feed_id, if_not_exists: true
  end
end
