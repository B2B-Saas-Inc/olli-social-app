# frozen_string_literal: true

# A workspace's colours, fonts and logo, kept in workspaces.settings. It is the
# company's, not any one feature's: Studio templates switch to it, and Link in
# bio pages draw themselves from it. The palette uses the template palette's
# keys, so switching restyles every layer that points at a palette token.
#
# The fonts can be any Google Fonts family or a family the workspace uploaded
# (BrandFonts::Library). The kit stores the family names only; where each comes
# from is worked out when it is read, so a kit saved before uploads existed
# reads as it did. A family that has gone (its files deleted) reads as Inter.
#
# The logo is the one chosen for the kit, else the company logo from Company
# settings, so a workspace that has uploaded a logo already has one here.
class BrandKit
  SETTINGS_KEY = "brand_kit"
  SLOTS = %w[heading body].freeze
  DEFAULT_FONT = Studio::TemplateSchema::DEFAULT_FONT

  # A font name that is neither on Google Fonts nor uploaded.
  class UnknownFont < StandardError; end

  def initialize(workspace)
    @workspace = workspace
  end

  def to_h
    stored = @workspace.settings.to_h[SETTINGS_KEY]
    stored = {} unless stored.is_a?(Hash)
    logo = logo_asset(stored["logo_asset_id"])
    fonts = read_fonts(stored["fonts"])
    {
      "palette" => Studio::TemplateSchema.normalize_palette(stored["palette"]),
      "fonts" => fonts.transform_values(&:family),
      "font_sources" => fonts.transform_values(&:to_h),
      "uploaded_fonts" => library.uploads.map { |font| BrandFontSerializer.new(font).as_json },
      "logo_asset_id" => logo&.id,
      "logo_url" => logo_url(logo),
      "configured" => stored.present?
    }
  end

  # Saves the kit. Raises ActiveRecord::RecordNotFound for a logo that is not
  # an image in this workspace, and UnknownFont for a font it can't find.
  def update!(attributes)
    attributes = attributes.to_h.deep_stringify_keys
    current = to_h
    logo_id = attributes.key?("logo_asset_id") ? attributes["logo_asset_id"].presence : current["logo_asset_id"]
    logo_id = @workspace.assets.asset_type_image.find(logo_id).id if logo_id
    fonts = current["fonts"].merge(chosen_fonts(attributes["fonts"]))

    kit = {
      "palette" => Studio::TemplateSchema.normalize_palette(current["palette"].merge(attributes["palette"].to_h)),
      "fonts" => fonts,
      "logo_asset_id" => logo_id
    }
    @workspace.update!(settings: @workspace.settings.to_h.merge(SETTINGS_KEY => kit))
    @library = nil
    to_h.tap { |saved| BrandFonts::GoogleFiles.prepare_later(saved["font_sources"].values) }
  end

  private

  def library
    @library ||= BrandFonts::Library.new(@workspace)
  end

  def read_fonts(raw)
    raw = {} unless raw.is_a?(Hash)
    SLOTS.index_with do |slot|
      library.resolve(raw[slot]) || library.resolve(DEFAULT_FONT)
    end
  end

  # The families asked for, by slot, as the library spells them.
  def chosen_fonts(raw)
    return {} unless raw.is_a?(Hash)

    raw.slice(*SLOTS).transform_values do |name|
      font = library.resolve(name)
      unless font
        raise UnknownFont, "There's no font called \"#{name.to_s.squish.truncate(60)}\". " \
                           "Pick one from the list, or upload it first."
      end

      font.family
    end
  end

  def logo_asset(id)
    return nil if id.blank?

    @workspace.assets.asset_type_image.find_by(id: id)
  end

  def logo_url(asset)
    return PublicBlobUrl.for(asset.file) if asset&.file&.attached?

    PublicBlobUrl.for(@workspace.logo_attachment)
  end
end
