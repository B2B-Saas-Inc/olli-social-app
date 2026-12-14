# frozen_string_literal: true

module BrandFonts
  # Keeps Olli's own copy of a Google Fonts family (TrueType, one file per
  # weight and style), so a Link in bio page can serve it from its own domain
  # without telling Google who visited, and the server can draw images in it.
  # Google answers a client it doesn't recognise as a browser with plain
  # TrueType files, which both uses need.
  module GoogleFiles
    CSS_URL = "https://fonts.googleapis.com/css2"
    FILE_HOST = "fonts.gstatic.com"
    USER_AGENT = "OlliSocial-FontCache/1.0"
    # The weights kept, where the family has them: what pages and templates use.
    WEIGHTS = [300, 400, 500, 600, 700, 800, 900].freeze
    MAX_FILE_BYTES = 10.megabytes
    FACE = /@font-face\s*\{(?<body>[^}]*)\}/m

    module_function

    # Queues a fetch for each Google family in +fonts+ (brand kit font
    # sources) that isn't kept yet, at most once an hour per family.
    def prepare_later(fonts)
      families = Array(fonts).select { |font| font["source"] == "google" }.pluck("family").uniq
      families.each do |family|
        next if GoogleFontFile.exists?(family: family)
        next unless Rails.cache.write("brand_fonts/google_fetch/#{family}", true, unless_exist: true, expires_in: 1.hour)

        GoogleFilesJob.perform_later(family)
      end
    end

    # Fetches and keeps the family's files. Returns the files kept.
    def fetch!(family)
      entry = Catalog.find(family)
      return [] unless entry

      faces(css_for(entry)).filter_map { |face| keep(entry["family"], face) }
    end

    # The family's stylesheet. Italics are asked for at 400 and 700 when the
    # family has any; a family whose italics stop short of that is asked again
    # without them, as Google refuses a request for a face it doesn't have.
    def css_for(entry)
      weights = entry["weights"] & WEIGHTS
      weights = entry["weights"].first(1) if weights.empty?
      upright = weights.map { |w| [0, w] }
      italics = entry["italic"] ? ([400, 700] & weights).map { |w| [1, w] } : []
      response = stylesheet(entry["family"], upright + italics)
      response = stylesheet(entry["family"], upright) if !response.success? && italics.any?
      raise Faraday::Error, "Google Fonts answered #{response.status}" unless response.success?

      response.body
    end

    def stylesheet(family, pairs)
      http.get(CSS_URL, { family: "#{family}:ital,wght@#{pairs.sort.map { |i, w| "#{i},#{w}" }.join(";")}" })
    end

    # [{ style:, weight:, url: }] from a Google Fonts stylesheet.
    def faces(css)
      css.to_s.scan(FACE).filter_map do |(body)|
        style = body[/font-style:\s*(normal|italic)/, 1]
        weight = body[/font-weight:\s*(\d{3})/, 1].to_i
        url = body[/url\((https:[^)\s]+)\)/, 1]
        { style: style, weight: weight, url: url } if style && BrandFont::WEIGHTS.include?(weight) && url
      end
    end

    def keep(family, face)
      found = GoogleFontFile.find_by(family: family, weight: face[:weight], style: face[:style])
      return found if found
      return nil unless URI.parse(face[:url]).host == FILE_HOST

      response = http.get(face[:url])
      return nil unless response.success? && response.body.bytesize.between?(1, MAX_FILE_BYTES)
      return nil unless BrandFont.detect_format(StringIO.new(response.body)) == "ttf"

      record = GoogleFontFile.new(family: family, weight: face[:weight], style: face[:style])
      record.file.attach(io: StringIO.new(response.body), filename: record.filename, content_type: record.content_type,
                         identify: false)
      record.save!
      record
    rescue ActiveRecord::RecordNotUnique
      GoogleFontFile.find_by(family: family, weight: face[:weight], style: face[:style])
    end

    def http
      Faraday.new(headers: { "User-Agent" => USER_AGENT }, request: { timeout: 20, open_timeout: 5 })
    end
  end
end
