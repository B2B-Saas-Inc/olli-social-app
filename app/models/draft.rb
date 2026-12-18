class Draft < ApplicationRecord
  include WorkspaceScoped
  include Auditable
  include AnnouncesActivity
  include CampaignInWorkspace

  announces_activity created: "draft_updated", updated: "draft_updated", destroyed: "draft_deleted"

  belongs_to :user
  # The first file. media_items holds them all, in order, with their image
  # descriptions (as on CalendarEvent); media_asset_id always names the first.
  belongs_to :media_asset, class_name: "Asset", optional: true
  # The automation run that wrote it, if any (spec 11.5).
  belongs_to :automation_run, optional: true
  # The writer run that wrote it (Agents::PlatformWriter), with its other
  # candidates and their scores.
  belongs_to :agent_run, optional: true
  # Who approved or rejected it, if it waited for approval.
  belongs_to :approved_by, class_name: "User", optional: true

  # none: never needed approval. waiting: a held automation or the agents
  # wrote it and a person must approve it before it is scheduled. approved:
  # a person approved it. rejected: a person turned it down; it stays a draft
  # its author can edit and schedule.
  APPROVAL_STATES = %w[none waiting approved rejected].freeze
  APPROVAL_NOTE_LIMIT = 1000

  before_validation { self.link_settings = ShortLinks::Plan.normalize(link_settings) }
  before_validation :keep_media_in_step
  validate { ShortLinks::Utm.errors(link_settings.to_h.fetch("utm", {})).each { |problem| errors.add(:link_settings, problem) } }

  # Active Storage
  has_many_attached :files

  after_create_commit :credit_points

  PLATFORMS = %w[linkedin twitter facebook instagram threads bluesky youtube slack].freeze

  MAX_LENGTH = 10_000
  # The fields a network's version may replace. One that is absent follows the
  # draft itself.
  # media_items replaces the files; media_asset_id alone replaces them with one.
  VERSION_FIELDS = %w[content replies media_asset_id media_items size_asset_id].freeze

  # Validations
  validates :content, presence: true, unless: :written_for_a_network?
  validates :content, length: { maximum: MAX_LENGTH }
  validates :platform, inclusion: { in: PLATFORMS }, allow_blank: true
  validates :approval_state, inclusion: { in: APPROVAL_STATES }
  validates :approval_note, length: { maximum: APPROVAL_NOTE_LIMIT }
  validate :variants_are_well_formed, if: :variants_changed?
  validate :files_are_in_workspace, if: -> { variants_changed? || setting_media_asset? || media_items_changed? }
  validate(if: :media_items_changed?) { (problem = Social::MediaList.problem(media_items)) && errors.add(:media_items, problem) }

  # Scopes
  scope :by_user, ->(user_id) { where(user_id: user_id) }
  scope :by_platform, ->(platform) { where(platform: platform) }
  scope :scheduled, -> { where.not(scheduled_for: nil) }
  scope :unscheduled, -> { where(scheduled_for: nil) }
  scope :upcoming, -> { where("scheduled_for > ?", Time.current).order(scheduled_for: :asc) }
  scope :by_campaign, ->(campaign_id) { where(campaign_id: campaign_id) }
  scope :waiting_for_approval, -> { where(approval_state: "waiting") }
  # Drafts the agents wrote outside an automation.
  scope :agent_written, -> { where.not(agent_run_id: nil).where(automation_run_id: nil) }

  # Waiting drafts this person may decide on: their own agent drafts, and for
  # an admin every waiting draft (others' agent drafts only to reject).
  def self.awaiting_decision_by(user, admin:)
    waiting = waiting_for_approval
    admin ? waiting : waiting.agent_written.where(user_id: user.id)
  end
  scope :search_content, ->(query) { where("content ILIKE ?", "%#{sanitize_sql_like(query)}%") }

  # Written by the agents for its author, outside an automation: the author or
  # an admin approves it. A held automation's draft is approved by an admin.
  def agent_written?
    agent_run_id.present? && automation_run_id.nil?
  end

  # The text the writer agent chose, before anyone edited it.
  def agent_original_text
    agent_run&.output.to_h.dig("candidates", 0, "text")
  end

  # What this draft posts to one network. media_items are its files in order,
  # each at the size this network gets; media_asset_id is the first of them.
  def version_for(platform)
    own = variants.fetch(platform.to_s, {})
    items = sized_items(platform, own_items(own), own["size_asset_id"])
    {
      content: own.fetch("content", content),
      replies: Array(own["replies"]),
      media_asset_id: items.first&.dig("asset_id"),
      media_items: items
    }.merge(own.slice("alt_text", "title", "visibility", "made_for_kids", "thumbnail_asset_id").symbolize_keys)
  end

  # The draft's own files, in order.
  def shared_media_items
    return media_items if media_items.is_a?(Array) && media_items.any?

    media_asset_id ? [{ "asset_id" => media_asset_id }] : []
  end

  private

  def own_items(own)
    return Social::MediaList.normalize(Array(own["media_items"])) if own.key?("media_items")
    return own["media_asset_id"].present? ? [{ "asset_id" => own["media_asset_id"] }] : [] if own.key?("media_asset_id")

    shared_media_items
  end

  # Each file at the size this network gets: for a merged video, the one its
  # version names, else the best fit or the size the draft names.
  def sized_items(platform, items, size_id)
    assets = workspace.assets.where(id: Social::MediaList.asset_ids(items)).index_by(&:id)
    items.each_with_index.map do |item, index|
      asset = assets[item["asset_id"]]
      next item unless asset

      item.merge("asset_id" => Assets::SizeChoice.pick(platform, asset, size_id: (size_id if index.zero?), fit: fit_media_sizes).id)
    end
  end

  # As on CalendarEvent: a list sets the first file; one file replaces the list.
  def keep_media_in_step
    if variants_changed? && variants.is_a?(Hash)
      variants.each_value { |own| own["media_items"] = Social::MediaList.normalize(own["media_items"]) if own.is_a?(Hash) && own.key?("media_items") }
    end
    if media_items_changed?
      self.media_items = Social::MediaList.normalize(media_items)
      self.media_asset_id = media_items.first&.dig("asset_id") if Social::MediaList.problem(media_items).nil?
    elsif setting_media_asset?
      self.media_items = media_asset_id ? [{ "asset_id" => media_asset_id }] : []
    end
  end

  def written_for_a_network?
    variants.is_a?(Hash) && variants.any? do |platform, own|
      own.is_a?(Hash) && (own["content"].present? || own["media_asset_id"].present? || Array(own["media_items"]).any? ||
                          (platform == "youtube" && own.present?))
    end
  end

  def setting_media_asset?
    media_asset_id_changed? || (media_asset_id.nil? && media_asset_id_before_type_cast.present?)
  end

  def variants_are_well_formed
    return if variants.is_a?(Hash) && variants.all? { |platform, own| version_well_formed?(platform, own) }

    errors.add(:variants, "are not valid")
  end

  def version_well_formed?(platform, own)
    return false unless SocialAccount::PLATFORMS.include?(platform) && own.is_a?(Hash)

    fields = Social::MediaRules::ALT_TEXT_PLATFORMS.include?(platform) ? VERSION_FIELDS + ["alt_text"] : VERSION_FIELDS
    fields += %w[title visibility made_for_kids thumbnail_asset_id] if platform == "youtube"
    return false if own.key?("title") && !own["title"].is_a?(String)
    return false if own.key?("visibility") && %w[private unlisted public].exclude?(own["visibility"])
    return false if own.key?("made_for_kids") && [true, false].exclude?(own["made_for_kids"])
    return false unless (own.keys - fields).empty?
    return false if own.key?("alt_text") && !(own["alt_text"].is_a?(String) && own["alt_text"].length <= 1000)
    return false if own.key?("media_items") && Social::MediaList.problem(own["media_items"])

    replies = own.fetch("replies", [])
    replies.is_a?(Array) && replies.size <= Social::PostRules::MAX_THREAD_REPLIES &&
      [own.fetch("content", ""), *replies].all? { |text| text.is_a?(String) && text.length <= MAX_LENGTH }
  end

  # Only files being attached now: one removed since leaves the draft editable.
  def files_are_in_workspace
    added = file_ids(variants) - file_ids(variants_was)
    added << media_asset_id_before_type_cast if setting_media_asset? && media_asset_id_before_type_cast.present?
    if media_items_changed?
      added += Social::MediaList.asset_ids(Array(media_items).grep(Hash)) - Social::MediaList.asset_ids(Array(media_items_was).grep(Hash))
    end
    return if added.all? { |id| workspace&.assets&.exists?(id: id) }

    errors.add(:media_asset, "was not found in this workspace")
  end

  def file_ids(versions)
    return [] unless versions.is_a?(Hash)

    versions.values.grep(Hash).flat_map do |own|
      own.values_at("media_asset_id", "size_asset_id", "thumbnail_asset_id").compact_blank +
        Social::MediaList.asset_ids(Array(own["media_items"]).grep(Hash)).compact_blank
    end
  end

  # Points::Reconcile credits anything this misses, so a failure here only delays it.
  # Points are for writing a draft; one an agent wrote earns none until it is
  # published.
  def credit_points
    return if agent_run_id

    Points::Ledger.new.draft_created(self)
  rescue ActiveRecord::ActiveRecordError => e
    Rails.error.report(e, handled: true, context: { draft_id: id })
  end
end
