class Draft < ApplicationRecord
  include WorkspaceScoped
  include Auditable
  include AnnouncesActivity

  announces_activity created: "draft_updated", updated: "draft_updated", destroyed: "draft_deleted"

  belongs_to :user
  belongs_to :campaign, optional: true

  # Active Storage
  has_many_attached :files

  PLATFORMS = %w[linkedin twitter facebook instagram slack].freeze

  # Validations
  validates :content, presence: true, length: { maximum: 10_000 }
  validates :platform, inclusion: { in: PLATFORMS }, allow_blank: true

  # Scopes
  scope :by_user, ->(user_id) { where(user_id: user_id) }
  scope :by_platform, ->(platform) { where(platform: platform) }
  scope :scheduled, -> { where.not(scheduled_for: nil) }
  scope :unscheduled, -> { where(scheduled_for: nil) }
  scope :upcoming, -> { where("scheduled_for > ?", Time.current).order(scheduled_for: :asc) }
  scope :by_campaign, ->(campaign_id) { where(campaign_id: campaign_id) }
  scope :search_content, ->(query) { where("content ILIKE ?", "%#{sanitize_sql_like(query)}%") }
end
