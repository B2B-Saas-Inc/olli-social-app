# frozen_string_literal: true

# A layout Studio read from a screenshot of a post: text, image and shape
# layers, some of them fields to fill in. +definition+ always holds what
# Studio::TemplateSchema.normalize returned.
class StudioTemplate < ApplicationRecord
  include WorkspaceScoped

  STATUSES = %w[extracting ready failed].freeze
  SOURCE_TYPES = %w[image/png image/jpeg image/webp].freeze
  MAX_SOURCE_BYTES = 10.megabytes

  belongs_to :created_by, class_name: "User", optional: true
  has_many :studio_renders, dependent: :destroy

  has_one_attached :source_image
  has_one_attached :thumbnail

  validates :name, presence: true, length: { maximum: 120 }
  validates :status, inclusion: { in: STATUSES }
  validate :definition_is_drawable, if: -> { status == "ready" }

  scope :recent, -> { order(created_at: :desc) }

  def ready? = status == "ready"
  def extracting? = status == "extracting"
  def failed? = status == "failed"

  def fields = Array(definition["fields"])

  def touch_used!
    self.class.where(id: id).update_all(["renders_count = renders_count + 1, last_used_at = ?", Time.current])
  end

  private

  def definition_is_drawable
    return if Array(definition["layers"]).any?

    errors.add(:definition, "has no layers")
  end
end
