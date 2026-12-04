# frozen_string_literal: true

class RssFeed < ApplicationRecord
  include WorkspaceScoped

  # The author's account may since have been deleted.
  belongs_to :creator, class_name: "User", inverse_of: :rss_feeds_created, optional: true
  validates :creator, presence: true, on: :create

  has_many :rss_feed_items, dependent: :destroy
  has_many :campaign_rss_feeds, dependent: :destroy
  has_many :campaigns, through: :campaign_rss_feeds

  enum :sync_status, { idle: 0, pending: 1, syncing: 2, success: 3, error: 4 }

  validates :url, presence: true, format: { with: URI::DEFAULT_PARSER.make_regexp(%w[http https]), message: "must be a valid HTTP/HTTPS URL" }
  validates :url, uniqueness: { scope: :workspace_id, message: "has already been added to this workspace" }
end
