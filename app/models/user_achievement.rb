# frozen_string_literal: true

class UserAchievement < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  TYPES = %w[
    first_post
    ten_post_club
    fifty_post_club
    campaign_champion
    impressions_10k
    impressions_50k
    impressions_100k
    top_performer
    streak_champion
  ].freeze

  validates :achievement_type, presence: true, inclusion: { in: TYPES }
  validates :earned_at, presence: true

  scope :by_type, ->(type) { where(achievement_type: type) }
  scope :recent, -> { order(earned_at: :desc) }
end
