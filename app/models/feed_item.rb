# frozen_string_literal: true

# Something the team is cleared, or asking, to share (spec 6, 11.2): a company
# post, a member's post, an RSS item or a clipped link.
class FeedItem < ApplicationRecord
  include WorkspaceScoped

  SOURCE_TYPES = %w[company_post member_post rss_item clip].freeze
  STATUSES = %w[pending approved dismissed].freeze
  ORIGINS = %w[app extension].freeze
  # The Feed tab's filter: Team posts, RSS feeds, Clipped.
  SOURCE_FILTERS = { "team" => %w[company_post member_post], "rss" => %w[rss_item], "clip" => %w[clip] }.freeze
  QUOTE_LIMIT = 500
  NOTE_LIMIT = 140
  # A dismissed item can be restored for this long, then it is deleted.
  RESTORE_WINDOW = 30.days

  belongs_to :submitted_by, class_name: "User", optional: true
  belongs_to :approved_by, class_name: "User", optional: true
  belongs_to :dismissed_by, class_name: "User", optional: true
  belongs_to :pinned_by, class_name: "User", optional: true

  # The picture, re-encoded: the whole image, and a 640px-wide one for cards.
  has_one_attached :image
  has_one_attached :card_image

  validates :source_type, inclusion: { in: SOURCE_TYPES }
  validates :status, inclusion: { in: STATUSES }
  validates :clip_origin, inclusion: { in: ORIGINS }, allow_nil: true
  validates :url, :canonical_url, presence: true, length: { maximum: 2048 }
  validates :quote, length: { maximum: QUOTE_LIMIT }
  validates :note, length: { maximum: NOTE_LIMIT }

  scope :visible, -> { where.not(status: "dismissed") }
  scope :approved, -> { where(status: "approved") }
  scope :pending, -> { where(status: "pending") }
  scope :dismissed, -> { where(status: "dismissed") }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :from_source, ->(filter) { SOURCE_FILTERS.key?(filter.to_s) ? where(source_type: SOURCE_FILTERS[filter.to_s]) : all }

  def pending? = status == "pending"
  def approved? = status == "approved"
  def dismissed? = status == "dismissed"
  def pinned? = pinned_at.present?
  def post? = %w[company_post member_post].include?(source_type)
  def clip? = source_type == "clip"

  # Minutes a pending item has waited for an admin (spec 17); nil once it has
  # left the queue.
  def minutes_waiting
    ((Time.current - created_at) / 60).floor if pending?
  end

  # The calendar event a synced post came from.
  def calendar_event
    CalendarEvent.find_by(id: source_id) if post? && source_id
  end
end
