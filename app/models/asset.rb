class Asset < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  # Empty when the uploader's account, or that of the feed's creator, is gone.
  belongs_to :uploader, class_name: "User", foreign_key: :uploaded_by_id, optional: true, inverse_of: :assets_uploaded

  # Active Storage
  has_one_attached :file

  has_many :scheduled_posts, class_name: "CalendarEvent", foreign_key: :media_asset_id,
                             inverse_of: :media_asset, dependent: nil
  before_destroy :keep_while_posts_are_waiting, prepend: true
  has_many :studio_renders, dependent: :delete_all

  # Enums
  # An unknown type is a validation error rather than an ArgumentError on
  # assignment. A missing one is the presence validation's to report.
  enum :asset_type, { image: 0, video: 1, link: 2, quote: 3, document: 4 }, prefix: true, validate: { allow_nil: true }

  # Validations
  validates :name, presence: true, length: { maximum: 255 }
  validates :asset_type, presence: true

  # Scopes
  scope :by_type, ->(type) { where(asset_type: type) }
  scope :by_tag, ->(tag) { where("? = ANY(tags)", tag) }
  scope :search_by_name, ->(query) { where("name ILIKE ?", "%#{sanitize_sql_like(query)}%") }
  scope :recent, -> { order(created_at: :desc) }

  # Methods
  def file_size_mb
    return nil unless file_size_bytes

    (file_size_bytes / 1_048_576.0).round(2)
  end

  private

  def keep_while_posts_are_waiting
    return if destroyed_by_association

    waiting = %i[scheduled publishing processing]
    thumbnails = workspace.calendar_events.where(platform: "youtube", status: waiting).where("youtube_options->>'thumbnail_asset_id' = ?", id)
    return unless scheduled_posts.exists?(status: waiting) || thumbnails.exists?

    errors.add(:base, "This file is attached to a scheduled post. Remove it from the post first.")
    throw :abort
  end
end
