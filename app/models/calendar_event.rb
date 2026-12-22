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
  # The first of the post's files. media_items holds all of them, in order, with
  # their image descriptions; media_asset_id always names the first, so that a
  # video, a single image and older clients work as before.
  belongs_to :media_asset, class_name: "Asset", optional: true
  # The draft this post was made from, when it was published through the API.
  belongs_to :draft, optional: true
  # The database clears calendar_event_id when an event goes; its links keep working.
  has_many :short_links, dependent: nil
  has_many :post_preview_links, dependent: :delete_all

  AUTHOR_TYPES = %w[personal organization].freeze
  validates :author_type, inclusion: { in: AUTHOR_TYPES }, allow_nil: true

  PLATFORMS = %w[linkedin twitter facebook instagram threads bluesky youtube slack].freeze
  # Networks Olli cannot post to: their posts are only ever imported.
  IMPORT_ONLY_PLATFORMS = %w[reddit].freeze

  # A published post's numbers: LinkedIn keeps them in linkedin_metrics, every
  # other network in post_metrics. Usable in SQL as a jsonb expression.
  METRICS_SQL = "(CASE WHEN calendar_events.platform = 'linkedin' THEN calendar_events.linkedin_metrics " \
                "ELSE calendar_events.post_metrics END)".freeze

  # Enums
  enum :status, { scheduled: 0, published: 1, failed: 2, publishing: 3, processing: 4 }, prefix: true

  # Validations
  validates :title, presence: true, length: { maximum: 200 }
  validates :publishing_alt_text, length: { maximum: 1000 }, allow_blank: true
  validate :alt_text_has_image, if: -> { publishing_alt_text.present? }
  validate :media_items_are_valid, if: :media_items_changed?
  validates :scheduled_for, presence: true
  validates :platform, inclusion: { in: ->(event) { event.imported? ? PLATFORMS + IMPORT_ONLY_PLATFORMS : PLATFORMS } },
                       allow_blank: true

  before_validation :follow_social_account
  before_validation :keep_media_in_step
  before_validation { self.link_settings = ShortLinks::Plan.normalize(link_settings) }
  validate { ShortLinks::Utm.errors(link_settings.to_h.fetch("utm", {})).each { |problem| errors.add(:link_settings, problem) } }
  validate :youtube_fields, if: -> { !imported? && social_account && (platform == "youtube" || youtube_options.present?) }
  validate :threads_container_content_is_kept
  validate :thread_replies_are_text, if: :thread_replies_changed?
  validate :posted_part_of_thread_is_kept, if: :partly_posted_thread?
  # A post imported from its network is already live there: Olli's rules for
  # what it may send do not apply to it.
  validate :social_post_is_valid, if: -> { !imported? && social_post_changed? }
  validate :x_post_is_not_repeated, if: :x_post_queued_or_changed?
  validate :x_is_in_plan, if: :x_post_planned?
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
  # Posts made in Olli, as against those imported from a connected account.
  scope :made_in_olli, -> { where(imported_at: nil) }

  # Made on the network, outside Olli, and imported so its numbers can be read
  # (PostImports::Run). Olli never publishes it or runs publish follow-ups for it.
  def imported?
    imported_at.present?
  end

  def auto_publish?
    social_account_id.present?
  end

  # Once a post is going out, or has gone out, its content is history.
  def publication_locked?
    auto_publish? && (status_publishing? || status_processing? || status_published?)
  end

  # Some of an X thread is live and the rest is not.
  def partly_posted_thread?
    !status_published? && thread_post_ids.present?
  end

  # The post's files, in order. A file removed from the Library since is left out.
  def media_assets
    return [media_asset].compact if media_items.blank? || !media_items.is_a?(Array)

    Social::MediaList.assets(workspace_id, media_items)
  end

  # The image description of this file on this post.
  def alt_text_for(asset_id)
    Array(media_items).find { |item| item.is_a?(Hash) && item["asset_id"] == asset_id }&.dig("alt_text")
  end

  # The post's numbers as last read from its network (see METRICS_SQL).
  def performance_metrics
    (platform == "linkedin" ? linkedin_metrics : post_metrics) || {}
  end

  # Whether the assignee can be given work in this workspace.
  def assignee_active_member?
    assigned_to.present? && assigned_to.member_of?(workspace)
  end

  private

  def youtube_fields
    unless platform == "youtube"
      errors.add(:youtube_options, "are only valid for YouTube")
      return
    end
    options = youtube_options
    unless title.present? && title.length <= 100 && !title.match?(/[<>]/)
      errors.add(:title,
                 "must be a YouTube title of 1–100 characters without angle brackets")
    end
    if content.to_s.bytesize > 5000 || content.to_s.match?(/[<>]/)
      errors.add(:content,
                 "must be a YouTube description of at most 5,000 bytes without angle brackets")
    end
    errors.add(:base, "YouTube needs an explicit made-for-kids choice.") unless [true, false].include?(options["made_for_kids"])
    visibility = options.fetch("visibility", "private")
    errors.add(:base, "YouTube visibility must be private, unlisted or public.") unless ::Youtube::OAuthService.visibilities.include?(visibility)
    return if options["thumbnail_asset_id"].blank?

    asset = workspace.assets.find_by(id: options["thumbnail_asset_id"])
    blob = asset&.file&.blob
    return if blob && %w[image/jpeg image/png].include?(blob.content_type) && blob.byte_size <= 2.megabytes

    errors.add(:base, "YouTube thumbnail must be a workspace JPEG or PNG up to 2 MB.")
  end

  def alt_text_has_image
    return if platform != "youtube" && media_asset&.file&.attached? && !Social::MediaRules.video?(media_asset.file.blob)

    errors.add(:publishing_alt_text, "requires an image")
  end

  # media_items, media_asset_id and publishing_alt_text describe the same files:
  # whichever was set brings the others in line. A list sets the first file and
  # its description; one file on its own replaces the list.
  def keep_media_in_step
    if media_items_changed?
      self.media_items = Social::MediaList.normalize(media_items)
      return unless Social::MediaList.problem(media_items).nil?

      first = media_items.first
      self.media_asset_id = first&.dig("asset_id")
      self.publishing_alt_text = first&.dig("alt_text")
    elsif media_asset_id_changed? || (media_asset_id.nil? && media_asset_id_before_type_cast.present?)
      self.media_items = media_asset_id ? [{ "asset_id" => media_asset_id, "alt_text" => publishing_alt_text.presence }.compact] : []
    elsif publishing_alt_text_changed? && media_items.is_a?(Array) && media_items.first.is_a?(Hash)
      first = media_items.first.merge("alt_text" => publishing_alt_text.presence).compact
      self.media_items = [first, *media_items.drop(1)]
    end
  end

  def media_items_are_valid
    problem = Social::MediaList.problem(media_items)
    return errors.add(:media_items, problem) if problem

    added = Social::MediaList.asset_ids(media_items) - Social::MediaList.asset_ids(Array(media_items_was).grep(Hash))
    return if added.empty? || Asset.where(workspace_id: workspace_id, id: added).count == added.size

    errors.add(:media_items, "name a file that is not in this workspace")
  end

  def threads_container_content_is_kept
    return unless publishing_state.to_h.slice("container_id", "rkey", "upload_session", "video_id").present? &&
                  changed.intersect?(%w[content media_asset_id media_items social_account_id publishing_alt_text youtube_options title])

    errors.add(:base, "Delivery has already started. Create a new post to change it.")
  end

  def thread_replies_are_text
    return if thread_replies.is_a?(Array) && thread_replies.all?(String)

    errors.add(:thread_replies, "must be a list of text")
  end

  # A retry carries on after the last post X accepted, so what is already there
  # cannot be changed from here.
  def posted_part_of_thread_is_kept
    sent_replies = thread_post_ids.size - 1
    kept = !changed.intersect?(%w[content social_account_id media_asset_id media_items]) &&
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
      (new_record? || changed.intersect?(%w[content thread_replies social_account_id media_asset_id media_items platform link_settings]))
  end

  def x_post_queued_or_changed?
    social_account&.platform == "twitter" && !status_failed? && scheduled_for.present? &&
      (new_record? || changed.intersect?(%w[content social_account_id scheduled_for status]))
  end

  # Checked only when an X post is first planned or moved to X, so that a
  # workspace that leaves the Team plan can still edit and delete its X posts.
  def x_post_planned?
    social_account&.platform == "twitter" && (new_record? || social_account_id_changed?)
  end

  def x_is_in_plan
    errors.add(:base, Social::XAccess::MESSAGE) unless Social::XAccess.allowed?(workspace)
  end

  def x_post_is_not_repeated
    errors.add(:base, Social::XDuplicate::MESSAGE) if Social::XDuplicate.planned_elsewhere?(self)
  end

  def social_post_is_valid
    errors.add(:social_account, "belongs to another workspace") if social_account.workspace_id != workspace_id
    errors.add(:media_asset, "belongs to another workspace") if media_asset && media_asset.workspace_id != workspace_id

    errors.add(:social_account, "is not connected") if %w[threads bluesky youtube].include?(social_account.platform) && !social_account.connected?

    problems = Social::PostRules.errors(social_account.platform, content, media_assets,
                                        replies: Array(thread_replies), workspace: workspace,
                                        link_settings: link_settings)
    problems.each do |message|
      errors.add(:base, message)
    end
  end
end
