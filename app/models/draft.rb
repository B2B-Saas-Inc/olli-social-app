class Draft < ApplicationRecord
  include WorkspaceScoped
  include Auditable
  include AnnouncesActivity
  include CampaignInWorkspace

  announces_activity created: "draft_updated", updated: "draft_updated", destroyed: "draft_deleted"

  belongs_to :user
  belongs_to :media_asset, class_name: "Asset", optional: true

  # Active Storage
  has_many_attached :files

  PLATFORMS = %w[linkedin twitter facebook instagram slack].freeze

  MAX_LENGTH = 10_000
  # The fields a network's version may replace. One that is absent follows the
  # draft itself.
  VERSION_FIELDS = %w[content replies media_asset_id].freeze

  # Validations
  validates :content, presence: true, unless: :written_for_a_network?
  validates :content, length: { maximum: MAX_LENGTH }
  validates :platform, inclusion: { in: PLATFORMS }, allow_blank: true
  validate :variants_are_well_formed, if: :variants_changed?
  validate :files_are_in_workspace, if: -> { variants_changed? || setting_media_asset? }

  # Scopes
  scope :by_user, ->(user_id) { where(user_id: user_id) }
  scope :by_platform, ->(platform) { where(platform: platform) }
  scope :scheduled, -> { where.not(scheduled_for: nil) }
  scope :unscheduled, -> { where(scheduled_for: nil) }
  scope :upcoming, -> { where("scheduled_for > ?", Time.current).order(scheduled_for: :asc) }
  scope :by_campaign, ->(campaign_id) { where(campaign_id: campaign_id) }
  scope :search_content, ->(query) { where("content ILIKE ?", "%#{sanitize_sql_like(query)}%") }

  # What this draft posts to one network.
  def version_for(platform)
    own = variants.fetch(platform.to_s, {})
    {
      content: own.fetch("content", content),
      replies: Array(own["replies"]),
      media_asset_id: own.fetch("media_asset_id", media_asset_id)
    }
  end

  private

  def written_for_a_network?
    variants.is_a?(Hash) && variants.values.any? { |own| own.is_a?(Hash) && own["content"].present? }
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
    return false unless (own.keys - VERSION_FIELDS).empty?

    replies = own.fetch("replies", [])
    replies.is_a?(Array) && replies.size <= Social::PostRules::MAX_THREAD_REPLIES &&
      [own.fetch("content", ""), *replies].all? { |text| text.is_a?(String) && text.length <= MAX_LENGTH }
  end

  # Only files being attached now: one removed since leaves the draft editable.
  def files_are_in_workspace
    added = file_ids(variants) - file_ids(variants_was)
    added << media_asset_id_before_type_cast if setting_media_asset? && media_asset_id_before_type_cast.present?
    return if added.all? { |id| workspace&.assets&.exists?(id: id) }

    errors.add(:media_asset, "was not found in this workspace")
  end

  def file_ids(versions)
    return [] unless versions.is_a?(Hash)

    versions.values.filter_map { |own| own["media_asset_id"].presence if own.is_a?(Hash) }
  end
end
