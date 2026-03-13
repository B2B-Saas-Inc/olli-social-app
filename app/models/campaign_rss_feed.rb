# frozen_string_literal: true

class CampaignRssFeed < ApplicationRecord
  belongs_to :campaign
  belongs_to :rss_feed

  # Allows ApplicationPolicy to resolve the workspace for authorization checks.
  delegate :workspace, to: :campaign

  validates :rss_feed_id, uniqueness: { scope: :campaign_id }
end
