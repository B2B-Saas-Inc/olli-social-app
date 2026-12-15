# frozen_string_literal: true

module BioPages
  # The look of a page. Five fixed palettes, every text and background pair above
  # WCAG AA contrast (checked in the specs), so a page is readable whatever the
  # owner picks. Fonts are the visitor's own system fonts: nothing is fetched
  # from a third party, which would tell that party who visited.
  module Themes
    extend ColorMath

    PRESETS = {
      "light" => { label: "Light", bg: "#FFFFFF", text: "#111827", muted: "#4B5563", button_bg: "#F3F4F6",
                   button_text: "#111827", border: "#D1D5DB", highlight_bg: "#111827", highlight_text: "#FFFFFF" },
      "dark" => { label: "Dark", bg: "#0B0F1A", text: "#F9FAFB", muted: "#CBD5E1", button_bg: "#1F2937",
                  button_text: "#F9FAFB", border: "#374151", highlight_bg: "#F9FAFB", highlight_text: "#0B0F1A" },
      "warm" => { label: "Warm", bg: "#FBF3E8", text: "#3B2412", muted: "#6B4F3A", button_bg: "#FFFFFF",
                  button_text: "#3B2412", border: "#E7D3B8", highlight_bg: "#B4441B", highlight_text: "#FFFFFF" },
      "mono" => { label: "Mono", bg: "#EDEDED", text: "#000000", muted: "#3D3D3D", button_bg: "#FFFFFF",
                  button_text: "#000000", border: "#000000", highlight_bg: "#000000", highlight_text: "#FFFFFF" },
      "bold" => { label: "Bold", bg: "#2F2BE0", text: "#FFFFFF", muted: "#E0E7FF", button_bg: "#FFFFFF",
                  button_text: "#1E1B8F", border: "#FFFFFF", highlight_bg: "#FDE047", highlight_text: "#1E1B8F" }
    }.freeze
    DEFAULT = "light"
    # "brand" is not a palette of its own: it is drawn from the workspace's
    # brand kit, so it follows the kit when the kit changes.
    BRAND = "brand"
    RADII = { "rounded" => "14px", "pill" => "999px", "square" => "2px" }.freeze
    # solid: filled. outline: a heavy line, no fill. soft: a faint tint.
    # shadow: a filled button with a hard offset shadow.
    BUTTON_STYLES = %w[solid outline soft shadow].freeze
    DEFAULT_BUTTON_STYLE = "solid"
    LIGHT = ColorMath::LIGHT
    DARK = ColorMath::DARK

    def self.preset?(value)
      PRESETS.key?(value.to_s) || value.to_s == BRAND
    end

    def self.preset_name(value)
      preset?(value) ? value.to_s : DEFAULT
    end

    def self.button_style_name(value)
      BUTTON_STYLES.include?(value.to_s) ? value.to_s : DEFAULT_BUTTON_STYLE
    end

    # The colours of a preset. "brand" takes the kit's palette when the
    # workspace has set one up, and the default look until it has.
    def self.colors(name, palette: nil)
      return from_palette(palette) if name.to_s == BRAND && palette

      PRESETS.fetch(PRESETS.key?(name.to_s) ? name.to_s : DEFAULT)
    end

    # Turns any five brand colours into a readable page. The text, the buttons
    # and the highlight are each moved to black or white if the brand's own
    # choice would be hard to read, so a brand kit can never make a page
    # unreadable.
    def self.from_palette(palette)
      background = hex6(palette["background"], LIGHT)
      text = readable(hex6(palette["text"], DARK), background)
      primary = hex6(palette["primary"], text)
      accent = hex6(palette["accent"], primary)
      accent = text if contrast(accent, background) < 1.5
      muted = mix(text, background, 0.72)
      muted = text if contrast(muted, background) < 4.5
      { label: "Your brand", bg: background, text: text, muted: muted, button_bg: primary, button_text: on(primary),
        border: mix(text, background, 0.25), highlight_bg: accent, highlight_text: on(accent) }
    end

    # What a button of +style+ needs: its fill, its text, its edge and how heavy
    # it is. Every text colour is checked against the fill it sits on (specs).
    def self.button(colors, style)
      bg = colors[:bg]
      case button_style_name(style)
      when "outline"
        { fill: "transparent", text: colors[:text], edge: colors[:text], width: "2px", shadow: "none" }
      when "soft"
        { fill: tint(colors), text: colors[:text], edge: "transparent", width: "1px", shadow: "none" }
      when "shadow"
        { fill: colors[:button_bg], text: colors[:button_text], edge: colors[:text], width: "2px",
          shadow: "4px 4px 0 #{colors[:text]}" }
      else
        edge = contrast(colors[:button_bg], bg) >= 1.5 ? colors[:button_bg] : colors[:border]
        { fill: colors[:button_bg], text: colors[:button_text], edge: edge, width: "1px", shadow: "none" }
      end
    end

    # How a link that "stands out" is drawn: always visibly different from the
    # page's other buttons. It takes the highlight colour, unless that is close to
    # what an ordinary button sits on (a brand whose accent is its button colour),
    # and then the page's text colour, or its background (one of the two is always far enough away). It is also heavier, and the page adds a star.
    def self.highlight(colors, style)
      style = button_style_name(style)
      against = %w[solid shadow].include?(style) ? colors[:button_bg] : colors[:bg]
      fill = [colors[:highlight_bg], colors[:text], colors[:bg]].find { |candidate| contrast(candidate, against) >= 2 }
      text = fill == colors[:highlight_bg] ? colors[:highlight_text] : on(fill)
      if style == "shadow"
        { fill: fill, text: text, edge: colors[:text], shadow: "4px 4px 0 #{colors[:text]}" }
      else
        { fill: fill, text: text, edge: fill, shadow: "0 0 0 3px #{colors[:bg]}, 0 0 0 5px #{fill}" }
      end
    end

    # A faint wash of the text colour over the page, for soft buttons and the
    # hover of outlined ones. Where the wash would leave the text under 4.5:1
    # (a mid-tone background) there is no wash.
    def self.tint(colors)
      wash = mix(colors[:text], colors[:bg], 0.08)
      contrast(colors[:text], wash) >= 4.5 ? wash : colors[:bg]
    end

    def self.radius(shape)
      RADII.fetch(shape.to_s, RADII["rounded"])
    end
  end
end
