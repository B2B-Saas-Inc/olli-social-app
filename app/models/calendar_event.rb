class CalendarEvent < ApplicationRecord
  include WorkspaceScoped
  include Auditable
  include AnnouncesActivity
  include CampaignInWorkspace

  announces_activity created: "calendar_event_updated", updated: "calendar_event_updated",
                     destroyed: "calendar_event_deleted"

  belongs_to :slack_amplification, optional: true
  has_many :scheduled_engagements, inverse_of: :calendar_event, dependent: :delete_all
  belongs_to :user # creator/owner
  belongs_to :assigned_to, class_name: "User", optional: true # optional assignee
  belongs_to :integration, optional: true
  belongs_to :recurrence_series, optional: true
  # An event with a social account is published automatically at scheduled_for.
  # Without one it is a planning entry only.
  belongs_to :social_account, optional: true
  belongs_to :media_asset, class_name: "Asset", optional: true

  AUTHOR_TYPES = %w[personal organization].freeze
  validates :author_type, inclusion: { in: AUTHOR_TYPES }, allow_nil: true

  PLATFORMS = %w[linkedin twitter facebook instagram slack].freeze

  # Enums
  enum :status, { scheduled: 0, published: 1, failed: 2, publishing: 3 }, prefix: true

  # Validations
  validates :title, presence: true, length: { maximum: 200 }
  validates :scheduled_for, presence: true
  validates :platform, inclusion: { in: PLATFORMS }, allow_blank: true

  before_validation :follow_social_account
  validate :thread_replies_are_text, if: :thread_replies_changed?
  validate :posted_part_of_thread_is_kept, if: :partly_posted_thread?
  validate :social_post_is_valid, if: :social_post_changed?
  validate :x_post_is_not_repeated, if: :x_post_queued_or_changed?
  # Checked only while the assignee is being set, so that an event whose
  # assignee has since left can still be edited and published.
  validate :assignee_must_be_active_member, if: :setting_assignee?

  # Scopes
  scope :upcoming, -> { where("scheduled_for > ?", Time.current).order(scheduled_for: :asc) }
  scope :past, -> { where("scheduled_for <= ?", Time.current).order(scheduled_for: :desc) }
  scope :by_platform, ->(platform) { where(platform: platform) }
  scope :by_status, ->(status) { where(status: status) }
  scope :in_range, ->(start_date, end_date) { where(scheduled_for: start_date..end_date) }
  scope :by_user, ->(user_id) { where(user_id: user_id) }

  def auto_publish?
    social_account_id.present?
  end

  # Once a post is going out, or has gone out, its content is history.
  def publication_locked?
    auto_publish? && (status_publishing? || status_published?)
  end

  # Some of an X thread is live and the rest is not.
  def partly_posted_thread?
    !status_published? && thread_post_ids.present?
  end

  # Whether the assignee can be given work in this workspace.
  def assignee_active_member?
    assigned_to.present? && assigned_to.member_of?(workspace)
  end

  private

  def thread_replies_are_text
    return if thread_replies.is_a?(Array) && thread_replies.all?(String)

    errors.add(:thread_replies, "must be a list of text")
  end

  # A retry carries on after the last post X accepted, so what is already there
  # cannot be changed from here.
  def posted_part_of_thread_is_kept
    sent_replies = thread_post_ids.size - 1
    kept = !changed.intersect?(%w[content social_account_id media_asset_id]) &&
           Array(thread_replies).first(sent_replies) == Array(thread_replies_was).first(sent_replies)
    return if kept

    errors.add(:base, "Part of this thread is already on X. Only the replies not yet posted can change.")
  end

  def setting_assignee?
    assigned_to_id_changed? || workspace_id_changed? || unreadable_assigned_to_id?
  end

  # Text that is not a UUID is read as no assignee at all.
  def unreadable_assigned_to_id?
    assigned_to_id.nil? && assigned_to_id_before_type_cast.present?
  end

  def assignee_must_be_active_member
    return if assigned_to_id.nil? && !unreadable_assigned_to_id?
    return if assignee_active_member?

    errors.add(:assigned_to, "is not an active member of this workspace")
  end

  def follow_social_account
    return unless social_account

    self.platform = social_account.platform
    self.integration = social_account.integration
    self.author_type = social_account.account_type
  end

  def social_post_changed?
    social_account.present? &&
      (new_record? || changed.intersect?(%w[content thread_replies social_account_id media_asset_id platform]))
  end

  def x_post_queued_or_changed?
    social_account&.platform == "twitter" && !status_failed? && scheduled_for.present? &&
      (new_record? || changed.intersect?(%w[content social_account_id scheduled_for status]))
  end

  def x_post_is_not_repeated
    errors.add(:base, Social::XDuplicate::MESSAGE) if Social::XDuplicate.planned_elsewhere?(self)
  end

  def social_post_is_valid
    errors.add(:social_account, "belongs to another workspace") if social_account.workspace_id != workspace_id
    errors.add(:media_asset, "belongs to another workspace") if media_asset && media_asset.workspace_id != workspace_id

    Social::PostRules.errors(social_account.platform, content, media_asset, replies: Array(thread_replies)).each do |message|
      errors.add(:base, message)
    end
  end
end
