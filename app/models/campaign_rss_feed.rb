# frozen_string_literal: true

class CampaignRssFeed < ApplicationRecord
  belongs_to :campaign
  belongs_to :rss_feed

  validates :rss_feed_id, uniqueness: { scope: :campaign_id }
end
