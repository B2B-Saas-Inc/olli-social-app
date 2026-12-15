# frozen_string_literal: true

# One thing on a Link in bio page: a link, a heading above a group of links, or
# an icon for a social profile. A link is a short link, so its clicks are counted.
class BioItem < ApplicationRecord
  include WorkspaceScoped

  KINDS = %w[link header social].freeze
  SOCIAL_NETWORKS = %w[instagram tiktok linkedin x facebook threads bluesky youtube snapchat pinterest whatsapp
                       spotify github twitch email website].freeze
  MAX_TITLE = 100
  MAX_URL = 2_048

  belongs_to :bio_page, inverse_of: :items
  belongs_to :thumbnail_asset, class_name: "Asset", optional: true
  has_many :short_links, dependent: :nullify

  enum :kind, KINDS.index_with(&:itself), prefix: true

  before_validation :clean

  validates :title, presence: true, length: { maximum: MAX_TITLE }, unless: :kind_social?
  validates :url, presence: true, length: { maximum: MAX_URL }, unless: :kind_header?
  validates :network, inclusion: { in: SOCIAL_NETWORKS }, if: :kind_social?
  validate :url_is_public, if: -> { url.present? && will_save_change_to_url? }
  validate :ends_after_start

  after_save :sync_short_link, if: -> { kind_link? || kind_social? }

  scope :enabled, -> { where(enabled: true) }
  scope :links, -> { where.not(kind: "header") }

  # Shown on the page at this moment: switched on and inside its schedule.
  def visible_at?(time = Time.current)
    enabled && (starts_at.nil? || starts_at <= time) && (ends_at.nil? || ends_at > time)
  end

  def scheduled?
    starts_at.present? || ends_at.present?
  end

  private

  def sync_short_link
    return unless saved_change_to_url? || saved_change_to_id?

    BioPages::LinkSync.new(bio_page).call(self)
  end

  def clean
    self.title = title.to_s.squish.first(MAX_TITLE)
    self.url = url.to_s.strip.presence
    self.network = network.to_s.downcase.presence
    self.network = nil unless kind_social?
    self.url = nil if kind_header?
  end

  def url_is_public
    return email_url_is_valid if kind_social? && network == "email"

    reason = ShortLinks::Plan.refusal(url)
    return if reason.nil?

    message = reason == :already_short ? "is already a short link, so use the address it goes to" : "must be a public web address (https://...)"
    errors.add(:url, message)
  end

  def email_url_is_valid
    errors.add(:url, "must look like mailto:you@example.com") unless url.match?(/\Amailto:[^\s@]+@[^\s@]+\.[^\s@]+\z/i)
  end

  def ends_after_start
    return unless starts_at && ends_at && ends_at <= starts_at

    errors.add(:ends_at, "must be after it starts")
  end
end
