class Asset < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  # Empty when the uploader's account, or that of the feed's creator, is gone.
  belongs_to :uploader, class_name: "User", foreign_key: :uploaded_by_id, optional: true, inverse_of: :assets_uploaded

  # Active Storage
  has_one_attached :file
  # A video's first frame, a cover someone uploaded, or a link's og:image.
  has_one_attached :thumbnail

  # A video or an image can hold the same content in several sizes: videos
  # merged in the Library, or the sizes Studio makes of one design. The main
  # asset is the one the Library lists; each other size names it in
  # rendition_of_id. A post points at the exact size it sends.
  MAX_SIZES = 6
  THUMBNAIL_KINDS = %w[first_frame cover og_image].freeze
  PREVIEW_STATUSES = %w[pending ready none failed].freeze

  belongs_to :main_asset, class_name: "Asset", foreign_key: :rendition_of_id, optional: true, inverse_of: :sizes
  has_many :sizes, -> { order(:created_at) }, class_name: "Asset", foreign_key: :rendition_of_id,
                                              inverse_of: :main_asset, dependent: :destroy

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
  validates :thumbnail_kind, inclusion: { in: THUMBNAIL_KINDS }, allow_nil: true
  validates :preview_status, inclusion: { in: PREVIEW_STATUSES }, allow_nil: true
  validate :size_belongs_to_a_main_asset, if: :rendition_of_id

  # Scopes
  scope :by_type, ->(type) { where(asset_type: type) }
  scope :by_tag, ->(tag) { where("? = ANY(tags)", tag) }
  scope :search_by_name, ->(query) { where("name ILIKE ?", "%#{sanitize_sql_like(query)}%") }
  scope :recent, -> { order(created_at: :desc) }
  scope :main, -> { where(rendition_of_id: nil) }

  # Methods
  def file_size_mb
    return nil unless file_size_bytes

    (file_size_bytes / 1_048_576.0).round(2)
  end

  # The asset the Library lists for this one's group.
  def group_main
    main_asset || self
  end

  # Every size of this content, main first. Just this asset when it has no others.
  def group
    main = group_main
    [main, *main.sizes]
  end

  def in_group_of?(other)
    other.present? && other.group_main.id == group_main.id
  end

  # The size of this content with that id, or nil when the id is not one of them.
  def size_with_id(id)
    group.find { |member| member.id == id }
  end

  # Width and height as shown, and length in seconds, once the file is analysed.
  def dimensions
    metadata = file.attached? ? file.blob.metadata : {}
    { width: metadata["width"], height: metadata["height"], duration: metadata["duration"] }
  end

  # Queues the thumbnail job this asset needs, if any. A cover someone uploaded
  # is never replaced.
  def queue_preview
    return if thumbnail_kind == "cover"

    if asset_type_video? && file.attached?
      update_columns(preview_status: "pending", preview_checked_at: Time.current)
      Assets::VideoPreviewJob.perform_later(id)
    elsif asset_type_link? && url.present?
      update_columns(preview_status: "pending", preview_checked_at: Time.current)
      Assets::LinkPreviewJob.perform_later(id)
    end
  end

  private

  def size_belongs_to_a_main_asset
    return errors.add(:rendition_of_id, "can't be the asset itself") if rendition_of_id == id

    main = main_asset
    kind = asset_type_image? ? "image" : "video"
    errors.add(:base, "Only videos and images can have sizes") unless asset_type_video? || asset_type_image?
    unless main&.workspace_id == workspace_id && main.asset_type == asset_type
      errors.add(:rendition_of_id,
                 "must be #{kind == "image" ? "an" : "a"} #{kind} in this workspace")
    end
    errors.add(:rendition_of_id, "must be a main #{kind}, not another size") if main&.rendition_of_id
    errors.add(:base, "A #{kind} with other sizes can't become a size itself") if persisted? && sizes.exists?
  end

  # Removing a main asset removes its sizes too, so any of them on a waiting
  # post keeps the whole group.
  def keep_while_posts_are_waiting
    return if destroyed_by_association

    ids = [id, *(rendition_of_id ? [] : sizes.ids)]
    waiting = %i[scheduled publishing processing]
    listed = "EXISTS (SELECT 1 FROM jsonb_array_elements(calendar_events.media_items) AS item WHERE item->>'asset_id' IN (?))"
    posts = workspace.calendar_events.where(status: waiting).where(media_asset_id: ids).or(
      workspace.calendar_events.where(status: waiting).where(listed, ids)
    )
    thumbnails = workspace.calendar_events.where(platform: "youtube", status: waiting).where("youtube_options->>'thumbnail_asset_id' IN (?)", ids)
    return unless posts.exists? || thumbnails.exists?

    what = if ids.one?
             "This file is"
           else
             "A size of this #{asset_type_image? ? "image" : "video"} is"
           end
    errors.add(:base, "#{what} attached to a scheduled post. Remove it from the post first.")
    throw :abort
  end
end
