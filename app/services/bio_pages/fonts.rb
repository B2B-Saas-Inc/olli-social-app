# frozen_string_literal: true

module BioPages
  # A page in the brand uses the kit's fonts. They are served from the page's
  # own domain (PublicFontsController): an uploaded font from the workspace's
  # files, a Google font from Olli's copy of it (BrandFonts::GoogleFiles), so
  # the page never sends its visitors to a font host. Each family is followed
  # by a close system font, for the moment before it loads and for a Google
  # family whose copy isn't ready yet.
  module Fonts
    SANS = BrandFonts::Library::SANS
    HEAVY = '"Arial Black","Helvetica Neue",Arial,sans-serif'
    CONDENSED = 'Impact,"Arial Narrow","Helvetica Neue",Arial,sans-serif'
    SERIF = BrandFonts::Library::SERIF
    # Families with a closer system relative than their category gives, or
    # that a caller may name without a category (src/lib/bioPages.ts fontStack).
    FAMILY = {
      "Archivo Black" => HEAVY, "Bebas Neue" => CONDENSED, "Oswald" => CONDENSED,
      "Playfair Display" => SERIF, "DM Serif Display" => SERIF, "Merriweather" => SERIF
    }.freeze
    CSS_FORMATS = { "woff2" => "woff2", "woff" => "woff", "ttf" => "truetype", "otf" => "opentype" }.freeze

    module_function

    # The CSS font-family value for a family, or the system stack for none.
    def stack(name, category = nil)
      name = css_name(name)
      return SANS if name.empty?

      %("#{name}",#{FAMILY.fetch(name) { BrandFonts::Library.fallback(category) }})
    end

    # @font-face rules for the kit's fonts (BrandKit#to_h "font_sources").
    def faces_css(workspace, sources)
      fonts = Array(sources&.values).uniq { |font| font["family"] }
      fonts.flat_map { |font| files_for(workspace, font).map { |file| face(font["family"], file) } }.join
    end

    def files_for(workspace, font)
      case font["source"]
      when "upload" then workspace.brand_fonts.of_family(font["family"]).ordered.to_a
      when "google"
        files = GoogleFontFile.of_family(font["family"]).to_a
        BrandFonts::GoogleFiles.prepare_later([font]) if files.empty?
        files
      else []
      end
    end

    def face(family, file)
      %(@font-face{font-family:"#{css_name(family)}";src:url(/_fonts/#{file.id}) format("#{CSS_FORMATS.fetch(file.file_format)}");) +
        %(font-weight:#{file.weight.to_i};font-style:#{file.style == "italic" ? "italic" : "normal"};font-display:swap}\n)
    end

    # A family name safe inside a quoted CSS string in a style element.
    def css_name(name)
      name.to_s.gsub(/["'\\<>;{}\n\r]/, "").squish
    end
  end
end
