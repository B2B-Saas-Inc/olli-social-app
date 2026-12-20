# frozen_string_literal: true

# A post design in Studio: text, image and shape layers, some of them fields to
# fill in. +origin+ says how it was started: read from a screenshot of a post,
# designed by Olli from a description (+prompt+), built by hand from a blank
# canvas, brought in from a Figma frame, or designed by the agents for one post
# ("agent": kept out of the template list). +source_ref+ holds what a later
# retry needs (the size asked for, the Figma file and frame). +definition+
# always holds what Studio::TemplateSchema.normalize returned.
class StudioTemplate < ApplicationRecord
  include WorkspaceScoped

  STATUSES = %w[extracting ready failed].freeze
  ORIGINS = %w[screenshot prompt blank figma agent].freeze
  # Origins whose build is an AI request against the plan's allowance.
  AI_ORIGINS = %w[screenshot prompt].freeze
  MAX_PROMPT = 1000
  SOURCE_TYPES = %w[image/png image/jpeg image/webp].freeze
  MAX_SOURCE_BYTES = 10.megabytes

  belongs_to :created_by, class_name: "User", optional: true
  has_many :studio_renders, dependent: :destroy

  has_one_attached :source_image
  has_one_attached :thumbnail

  validates :name, presence: true, length: { maximum: 120 }
  validates :status, inclusion: { in: STATUSES }
  validates :origin, inclusion: { in: ORIGINS }
  validates :prompt, length: { maximum: MAX_PROMPT }
  validate :definition_is_drawable, if: -> { status == "ready" }

  scope :recent, -> { order(created_at: :desc) }
  # The templates people pick from: not the one-off designs agents made.
  scope :listed, -> { where.not(origin: "agent") }

  def ready? = status == "ready"
  def extracting? = status == "extracting"
  def failed? = status == "failed"

  def fields = Array(definition["fields"])
  def ai_built? = AI_ORIGINS.include?(origin)

  def touch_used!
    self.class.where(id: id).update_all(["renders_count = renders_count + 1, last_used_at = ?", Time.current])
  end

  private

  def definition_is_drawable
    return if Array(definition["layers"]).any?

    errors.add(:definition, "has no layers")
  end
end
