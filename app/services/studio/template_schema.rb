# frozen_string_literal: true

module Studio
  # The one place that decides what a template definition may hold. Both the AI
  # reading of a screenshot and every edit from the browser pass through
  # +normalize+, so a stored definition is always one the editor can draw:
  # unknown keys are dropped, numbers are clamped, colours and fonts fall back
  # to safe values, and every field is bound to something that shows it.
  module TemplateSchema
    class Invalid < StandardError; end

    VERSION = 1

    # The families Studio loads in the browser. A template may name no other.
    FONTS = [
      "Inter", "Poppins", "Montserrat", "Playfair Display", "DM Serif Display", "Roboto",
      "Lato", "Oswald", "Bebas Neue", "Space Grotesk", "Merriweather", "Archivo Black"
    ].freeze
    DEFAULT_FONT = "Inter"

    PALETTE_KEYS = %w[primary secondary accent text background].freeze
    DEFAULT_PALETTE = {
      "primary" => "#2563EB", "secondary" => "#0F172A", "accent" => "#F59E0B",
      "text" => "#0F172A", "background" => "#FFFFFF"
    }.freeze

    # Common social sizes. A screenshot's creative is snapped to the closest.
    CANVAS_SIZES = [[1080, 1080], [1080, 1350], [1080, 1920], [1200, 628], [1600, 900]].freeze
    MIN_CANVAS = 200
    MAX_CANVAS = 4000

    MAX_LAYERS = 40
    MAX_FIELDS = 20
    MAX_TEXT = 2000
    LAYER_TYPES = %w[text image shape].freeze
    FIELD_KINDS = %w[text long_text image].freeze
    SHAPES = %w[rect ellipse line].freeze
    ALIGNS = %w[left center right].freeze
    VERTICAL_ALIGNS = %w[top middle bottom].freeze
    TRANSFORMS = %w[none uppercase lowercase].freeze
    FITS = %w[cover contain].freeze
    IF_EMPTY = %w[sample hide].freeze

    # What a layer can be bound to from an RSS item, as {{token}}. The browser
    # fills them (src/lib/studio/feed.ts); docs/studio-feed-fields.md lists them.
    FEED_TOKENS = %w[title description link author published_at image feed_name].freeze
    TOKEN_PATTERN = /\{\{\s*([a-z_]+)\s*\}\}/i
    MAX_BIND = 500

    HEX = /\A#(?:\h{3}|\h{6}|\h{8})\z/
    TOKEN = /\Apalette\.(#{PALETTE_KEYS.join("|")})\z/
    UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
    ID = /\A[a-z0-9][a-z0-9_-]{0,39}\z/

    extend Values
    extend Layers
    extend FillValues
    extend FeedBinding
    extend Sizes

    module_function

    # Returns a clean definition (string keys) or raises Invalid when nothing
    # drawable is left.
    def normalize(raw)
      raw = deep_stringify(raw)
      raise Invalid, "The template is not a JSON object." unless raw.is_a?(Hash)

      canvas = normalize_canvas(raw["canvas"])
      ids = []
      layers = Array(raw["layers"]).first(MAX_LAYERS).filter_map do |layer|
        normalize_layer(layer, canvas, ids)
      end
      raise Invalid, "No layers could be read from the template." if layers.empty?

      give_bound_layers_fields(layers)
      sizes = normalize_sizes(raw["sizes"], canvas, layers)
      all_layers = layers + sizes.flat_map { |size| size["layers"] }
      caption = normalize_caption(raw["caption"])
      fields = normalize_fields(raw["fields"], all_layers, caption)
      drop_mismatched_fields(all_layers, fields)

      {
        "schema_version" => VERSION,
        "canvas" => canvas,
        "palette" => normalize_palette(raw["palette"]),
        "fonts" => normalize_fonts(raw["fonts"]),
        "caption" => caption,
        "layers" => layers,
        "fields" => fields,
        "sizes" => sizes.presence
      }.compact
    end

    # The canvas size nearest to the creative's shape.
    def canvas_size_for(width, height)
      ratio = width.to_f / [height.to_f, 1].max
      CANVAS_SIZES.min_by { |w, h| (Math.log(w.to_f / h) - Math.log([ratio, 0.01].max)).abs }
    end

    def normalize_canvas(raw)
      raw = {} unless raw.is_a?(Hash)
      width = int(raw["width"], 1080, MIN_CANVAS, MAX_CANVAS)
      height = int(raw["height"], 1080, MIN_CANVAS, MAX_CANVAS)
      {
        "width" => width, "height" => height, "background" => normalize_background(raw["background"]),
        "safe_area" => normalize_safe_area(raw["safe_area"], width, height)
      }.compact
    end

    def normalize_background(raw)
      raw = {} unless raw.is_a?(Hash)
      if raw["type"] == "gradient"
        colors = Array(raw["colors"]).filter_map { |c| color(c, nil) }.first(3)
        return { "type" => "gradient", "colors" => colors, "angle" => num(raw["angle"], 180, 0, 360) } if colors.size >= 2
      end
      { "type" => "solid", "color" => color(raw["color"], "palette.background") }
    end

    def normalize_palette(raw)
      raw = {} unless raw.is_a?(Hash)
      PALETTE_KEYS.index_with { |key| hex(raw[key]) || DEFAULT_PALETTE[key] }
    end

    def normalize_fonts(raw)
      raw = {} unless raw.is_a?(Hash)
      { "heading" => font(raw["heading"]), "body" => font(raw["body"]) }
    end

    def normalize_caption(raw)
      return nil unless raw.is_a?(Hash)

      text = raw["text"].to_s.strip.slice(0, MAX_TEXT)
      { "text" => text, "field" => "caption", "bind" => text_bind(raw["bind"]) }.compact
    end
  end
end
