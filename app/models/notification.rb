class Notification < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  belongs_to :user

  TYPES = %w[
    campaign_assigned campaign_completed
    invitation_received invitation_accepted
    amplification_request amplification_completed
    calendar_reminder content_published content_failed
    mention_detected
    billing_alert
    bio_link_disabled
    system_announcement
    support_ticket_reply
    feed_item_pending feed_item_approved feed_item_dismissed
    automation_failed automation_disabled automation_draft_waiting
    agent_drafts_waiting
  ].freeze

  # Validations
  validates :notification_type, presence: true, inclusion: { in: TYPES }
  validates :title, presence: true

  # Scopes
  scope :unread, -> { where(read_at: nil) }
  scope :read, -> { where.not(read_at: nil) }
  scope :by_type, ->(type) { where(notification_type: type) }
  scope :recent, -> { order(created_at: :desc) }
  scope :for_user, ->(user_id) { where(user_id: user_id) }

  # Methods
  def read?
    read_at.present?
  end

  def mark_read!
    update!(read_at: Time.current) unless read?
  end

  def self.mark_all_read!(user_id:, workspace_id:)
    where(user_id: user_id, workspace_id: workspace_id, read_at: nil)
      .update_all(read_at: Time.current)
  end
end
