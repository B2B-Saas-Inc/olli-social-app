# frozen_string_literal: true

class ExtensionAnalyticsSnapshot < ApplicationRecord
  include WorkspaceScoped

  belongs_to :user
  belongs_to :workspace
  belongs_to :extension_token

  SNAPSHOT_TYPES = %w[
    profile_views
    search_appearances
    ssi_score
    post_impressions
    audience_demographics
    follower_growth
  ].freeze

  validates :snapshot_type, presence: true, inclusion: { in: SNAPSHOT_TYPES }
  validates :data, presence: true
  validates :collected_at, presence: true

  scope :by_type, ->(type) { where(snapshot_type: type) }
  scope :recent, -> { order(collected_at: :desc) }
  scope :in_range, ->(start_date, end_date) { where(collected_at: start_date..end_date) }
end
