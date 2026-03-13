# frozen_string_literal: true

class RssFeedItem < ApplicationRecord
  include WorkspaceScoped

  belongs_to :rss_feed
  belongs_to :asset, optional: true

  validates :guid, presence: true, uniqueness: { scope: :rss_feed_id }
  validates :url, presence: true

  scope :recent, -> { order(published_at: :desc) }
end
