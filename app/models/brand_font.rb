# frozen_string_literal: true

# One font file a workspace uploaded for its brand kit: a family name the
# workspace chose, with the weight and style this file draws. A family is all
# the files that share its name, so a workspace uploads Regular, Bold and
# Italic separately and picks the family once.
#
# The bytes decide the format, not the filename or the browser's declared
# type, which for fonts is often application/octet-stream. Whether the
# workspace may use the font is its own responsibility; the upload form says so.
class BrandFont < ApplicationRecord
  include WorkspaceScoped

  FORMATS = %w[woff2 woff ttf otf].freeze
  WEIGHTS = (100..900).step(100).to_a.freeze
  STYLES = %w[normal italic].freeze
  # What the browser falls back to while the font loads, or when it can't.
  CATEGORIES = %w[sans-serif serif display handwriting monospace].freeze
  MAX_BYTES = 5.megabytes
  MAX_PER_WORKSPACE = 40
  # A family name is written into CSS and Pango markup, so it keeps to
  # characters that need no escaping there.
  FAMILY_FORMAT = /\A[\p{L}\p{N}][\p{L}\p{N} &.+_-]*\z/
  CONTENT_TYPES = { "woff2" => "font/woff2", "woff" => "font/woff", "ttf" => "font/ttf", "otf" => "font/otf" }.freeze

  belongs_to :uploader, class_name: "User", foreign_key: :uploaded_by_id, optional: true, inverse_of: :brand_fonts_uploaded
  has_one_attached :file

  before_validation :squish_family

  # Messages for these are in config/locales/en.yml.
  validates :family, presence: true, length: { maximum: 60 }, format: { with: FAMILY_FORMAT, allow_blank: true }
  validates :weight, inclusion: { in: WEIGHTS }
  validates :style, inclusion: { in: STYLES }
  validates :category, inclusion: { in: CATEGORIES }
  validates :file_format, inclusion: { in: FORMATS }
  validate :file_is_attached
  validate :face_is_new, if: -> { family.present? && workspace_id.present? }
  validate :room_for_another, on: :create

  scope :ordered, -> { order(Arel.sql("lower(family)"), :weight, :style) }

  # The format of a font file from its first bytes, or nil for anything else.
  def self.detect_format(io)
    head = io.read(4).to_s.b
    io.rewind
    case head
    when "wOF2" then "woff2"
    when "wOFF" then "woff"
    when "OTTO" then "otf"
    when "\x00\x01\x00\x00".b, "true" then "ttf"
    end
  end

  # The workspace's files of a family, matched as the brand kit matches names.
  def self.of_family(family)
    where("lower(family) = ?", family.to_s.strip.downcase)
  end

  def content_type
    CONTENT_TYPES.fetch(file_format)
  end

  def filename
    "#{family.parameterize}-#{weight}#{"-italic" if style == "italic"}.#{file_format}"
  end

  private

  def squish_family
    self.family = family.to_s.squish.presence
  end

  def file_is_attached
    errors.add(:file, "must be a font file") unless file.attached?
  end

  def face_is_new
    taken = workspace.brand_fonts.of_family(family).where(weight: weight, style: style).where.not(id: id)
    errors.add(:base, "#{family} #{weight} #{style} is already uploaded. Delete it first to replace it.") if taken.exists?
  end

  def room_for_another
    return unless workspace && workspace.brand_fonts.count >= MAX_PER_WORKSPACE

    errors.add(:base, "A workspace can keep up to #{MAX_PER_WORKSPACE} font files. Delete one to add another.")
  end
end
