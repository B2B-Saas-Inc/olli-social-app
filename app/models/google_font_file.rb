# frozen_string_literal: true

# A Google Fonts file Olli keeps a copy of (TrueType, one weight and style), so
# a Link in bio page can serve a brand kit's Google font from its own domain
# and server-drawn images can set text in it. Shared by every workspace: the
# files are the same for all of them. BrandFonts::GoogleFiles fetches them.
class GoogleFontFile < ApplicationRecord
  has_one_attached :file

  validates :family, presence: true
  validates :weight, inclusion: { in: BrandFont::WEIGHTS }
  validates :style, inclusion: { in: BrandFont::STYLES }

  scope :of_family, ->(family) { where(family: family).order(:style, :weight) }

  def content_type
    "font/ttf"
  end

  def file_format
    "ttf"
  end

  def filename
    "#{family.parameterize}-#{weight}#{"-italic" if style == "italic"}.ttf"
  end
end
