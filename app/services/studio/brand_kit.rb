# frozen_string_literal: true

module Studio
  # A workspace's colours, fonts and logo, kept in workspaces.settings so any
  # template can switch to them. The palette uses the template palette's keys,
  # so switching restyles every layer that points at a palette token.
  class BrandKit
    SETTINGS_KEY = "brand_kit"

    def initialize(workspace)
      @workspace = workspace
    end

    def to_h
      stored = @workspace.settings.to_h[SETTINGS_KEY]
      stored = {} unless stored.is_a?(Hash)
      logo = logo_asset(stored["logo_asset_id"])
      {
        "palette" => TemplateSchema.normalize_palette(stored["palette"]),
        "fonts" => TemplateSchema.normalize_fonts(stored["fonts"]),
        "logo_asset_id" => logo&.id,
        "configured" => stored.present?
      }
    end

    # Saves the kit. Raises ActiveRecord::RecordNotFound for a logo that is not
    # an image in this workspace.
    def update!(attributes)
      attributes = attributes.to_h.deep_stringify_keys
      current = to_h
      logo_id = attributes.key?("logo_asset_id") ? attributes["logo_asset_id"].presence : current["logo_asset_id"]
      logo_id = @workspace.assets.asset_type_image.find(logo_id).id if logo_id

      kit = {
        "palette" => TemplateSchema.normalize_palette(current["palette"].merge(attributes["palette"].to_h)),
        "fonts" => TemplateSchema.normalize_fonts(current["fonts"].merge(attributes["fonts"].to_h)),
        "logo_asset_id" => logo_id
      }
      @workspace.update!(settings: @workspace.settings.to_h.merge(SETTINGS_KEY => kit))
      to_h
    end

    private

    def logo_asset(id)
      return nil if id.blank?

      @workspace.assets.asset_type_image.find_by(id: id)
    end
  end
end
