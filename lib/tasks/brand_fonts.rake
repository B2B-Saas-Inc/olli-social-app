# frozen_string_literal: true

namespace :brand_fonts do
  desc "Rebuild config/fonts/google_fonts.json, the Google Fonts catalog used when no API key is set"
  task refresh_catalog: :environment do
    categories = { "Sans Serif" => "sans-serif", "Serif" => "serif", "Display" => "display",
                   "Handwriting" => "handwriting", "Monospace" => "monospace" }
    response = Faraday.new(request: { timeout: 30 }).get("https://fonts.google.com/metadata/fonts")
    abort "Google Fonts metadata answered #{response.status}" unless response.success?

    families = JSON.parse(response.body.sub(/\A\)\]\}'\s*/, "")).fetch("familyMetadataList")
    entries = families.select { |f| f.fetch("isOpenSource", true) }
                      .sort_by { |f| [f["popularity"] || 99_999, f["family"]] }
                      .map do |f|
      keys = f["fonts"].keys
      upright = keys.reject { |k| k.end_with?("i") }.map(&:to_i)
      { family: f["family"], category: categories.fetch(f["category"], "sans-serif"),
        weights: (upright.presence || keys.map(&:to_i)).uniq.sort, italic: keys.any? { |k| k.end_with?("i") } }
    end

    lines = entries.map { |entry| JSON.generate(entry) }
    BrandFonts::Catalog::BUNDLED.write("[\n#{lines.join(",\n")}\n]\n")
    puts "#{entries.size} families written to #{BrandFonts::Catalog::BUNDLED}"
  end
end
