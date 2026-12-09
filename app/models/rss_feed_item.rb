# frozen_string_literal: true

class RssFeedItem < ApplicationRecord
  include WorkspaceScoped

  belongs_to :rss_feed
  belongs_to :asset, optional: true
  has_many :studio_renders, dependent: :nullify

  # The item's picture as Studio draws it: fetched once from the feed's server
  # and re-encoded, so the canvas never loads an outside address itself.
  has_one_attached :studio_image

  validates :guid, presence: true, uniqueness: { scope: :rss_feed_id }
  validates :url, presence: true

  scope :recent, -> { order(published_at: :desc) }
end
