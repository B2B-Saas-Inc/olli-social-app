# frozen_string_literal: true

class FollowerSnapshot < ApplicationRecord
  include WorkspaceScoped

  belongs_to :workspace
  belongs_to :integration

  validates :platform, presence: true
  validates :snapshot_date, presence: true
  validates :follower_count, presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :snapshot_date, uniqueness: { scope: :integration_id }

  scope :by_platform, ->(platform) { where(platform: platform) }
  scope :recent, -> { order(snapshot_date: :desc) }
  scope :in_range, ->(start_date, end_date) { where(snapshot_date: start_date..end_date) }
end
