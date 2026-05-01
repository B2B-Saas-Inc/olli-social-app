class Asset < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  belongs_to :uploader, class_name: "User", foreign_key: :uploaded_by_id, inverse_of: :assets_uploaded

  # Active Storage
  has_one_attached :file

  # Enums
  enum :asset_type, { image: 0, video: 1, link: 2, quote: 3, document: 4 }, prefix: true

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
end
