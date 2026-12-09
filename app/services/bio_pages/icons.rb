# frozen_string_literal: true

module BioPages
  # The social icons a page draws, one line-art set in a 24 x 24 grid. The
  # shapes live in config/bio/icons.json, which the app's preview reads too, so
  # the page and its preview cannot drift apart. The markup is built here from
  # that file alone: nothing a user types ever reaches it.
  module Icons
    DATA = JSON.parse(Rails.root.join("config/bio/icons.json").read).freeze
    NETWORKS = DATA.keys.freeze
    # plain: the bare glyph. outline: a ring. filled: the page's button colours.
    # brand: each network's own colour.
    STYLES = %w[plain outline filled brand].freeze
    DEFAULT_STYLE = "outline"
    SVG_ATTRS = 'class="ico" viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" ' \
                'stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false"'

    def self.style_name(value)
      STYLES.include?(value.to_s) ? value.to_s : DEFAULT_STYLE
    end

    def self.label(network)
      DATA.dig(network.to_s, "label") || network.to_s.capitalize
    end

    def self.brand_color(network)
      DATA.dig(network.to_s, "brand") || "#374151"
    end

    # The glyph on a network-coloured circle: white, unless the colour is too
    # light for white to be seen (a symbol needs 3:1), then black.
    def self.glyph_on_brand(network)
      Themes.contrast(brand_color(network), "#FFFFFF") >= 3 ? "#FFFFFF" : "#000000"
    end

    def self.svg(network)
      shapes = DATA.dig(network.to_s, "shapes") || DATA.dig("website", "shapes")
      "<svg #{SVG_ATTRS}>#{shapes.map { |shape| element(shape) }.join}</svg>"
    end

    def self.element(shape)
      kind, value = shape.first
      case kind
      when "path" then %(<path d="#{value}"/>)
      when "circle" then %(<circle cx="#{value[0]}" cy="#{value[1]}" r="#{value[2]}"/>)
      when "rect" then %(<rect x="#{value[0]}" y="#{value[1]}" width="#{value[2]}" height="#{value[3]}" rx="#{value[4]}"/>)
      end
    end
  end
end
