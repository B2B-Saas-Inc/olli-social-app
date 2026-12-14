# frozen_string_literal: true

module BrandFonts
  # Every family on Google Fonts, most popular first, as
  # { "family", "category", "weights", "italic" }. With GOOGLE_FONTS_API_KEY
  # set it comes from the Google Fonts Developer API, kept for a day; without
  # one, or when the API fails, from the copy bundled in
  # config/fonts/google_fonts.json (rake brand_fonts:refresh_catalog rebuilds it).
  module Catalog
    BUNDLED = Rails.root.join("config/fonts/google_fonts.json")
    API_URL = "https://www.googleapis.com/webfonts/v1/webfonts"
    CACHE_KEY = "brand_fonts/google_catalog/v1"
    CATEGORIES = BrandFont::CATEGORIES

    module_function

    def all
      api_key.present? ? (from_api || bundled) : bundled
    end

    # The catalog entry for a family name, matched without regard to case.
    def find(name)
      wanted = name.to_s.squish.downcase
      return nil if wanted.empty?

      all.find { |entry| entry["family"].downcase == wanted }
    end

    def bundled
      @bundled ||= JSON.parse(BUNDLED.read).freeze
    end

    def api_key
      ENV.fetch("GOOGLE_FONTS_API_KEY", nil)
    end

    def from_api
      Rails.cache.fetch(CACHE_KEY, expires_in: 1.day, skip_nil: true) do
        response = Faraday.new(request: { timeout: 10, open_timeout: 5 })
                          .get(API_URL, { key: api_key, sort: "popularity" })
        items = JSON.parse(response.body)["items"] if response.success?
        items.present? ? items.filter_map { |item| from_api_item(item) }.freeze : nil
      end
    rescue Faraday::Error, JSON::ParserError => e
      Rails.logger.warn("[BrandFonts::Catalog] Google Fonts API failed, using the bundled catalog: #{e.class}")
      nil
    end

    # The Developer API names variants "regular", "italic", "700", "700italic".
    def from_api_item(item)
      variants = Array(item["variants"]).map(&:to_s)
      return nil if item["family"].blank? || variants.empty?

      weights = variants.reject { |v| v.end_with?("italic") }.map { |v| v == "regular" ? 400 : v.to_i }
      weights = [400] if weights.empty?
      category = CATEGORIES.include?(item["category"]) ? item["category"] : "sans-serif"
      { "family" => item["family"], "category" => category, "weights" => weights.uniq.sort,
        "italic" => variants.any? { |v| v.end_with?("italic") } }
    end
  end
end
