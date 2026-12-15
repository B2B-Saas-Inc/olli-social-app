# frozen_string_literal: true

module BioPages
  # The colour maths a page's look is built from: WCAG contrast, and moving a
  # colour to black or white when its own choice would be hard to read. Extended
  # into BioPages::Themes, so it is called as Themes.contrast and the like.
  module ColorMath
    LIGHT = "#FFFFFF"
    DARK = "#000000"

    # A colour that can be read on +background+: itself, else black or white.
    def readable(color, background)
      return color if contrast(color, background) >= 4.5

      on(background)
    end

    # Black or white, whichever reads better on +color+. Black, not a soft
    # near-black: the softer shades fall under 4.5 on mid tones.
    def on(color)
      contrast(color, LIGHT) >= contrast(color, DARK) ? LIGHT : DARK
    end

    # +weight+ of the first colour with the rest of the second, as #RRGGBB.
    def mix(first, second, weight)
      one = rgb(first)
      two = rgb(second)
      channels = one.zip(two).map { |a, b| ((a * weight) + (b * (1 - weight))).round }
      "##{channels.map { |channel| channel.to_s(16).rjust(2, "0") }.join.upcase}"
    end

    def rgb(hex)
      hex.delete_prefix("#").scan(/../).map { |pair| pair.to_i(16) }
    end

    # #RRGGBB from the #RGB, #RRGGBB or #RRGGBBAA a kit may hold.
    def hex6(value, fallback)
      raw = value.to_s.strip
      return fallback unless raw.match?(/\A#(?:\h{3}|\h{6}|\h{8})\z/)

      raw = "##{raw[1..3].chars.map { |char| char * 2 }.join}" if raw.length == 4
      raw[0, 7].upcase
    end

    # WCAG relative luminance and contrast ratio of two #RRGGBB colours.
    def contrast(first, second)
      high, low = [luminance(first), luminance(second)].minmax.reverse
      ((high + 0.05) / (low + 0.05)).round(2)
    end

    def luminance(hex)
      red, green, blue = hex.delete_prefix("#").scan(/../).map { |pair| pair.to_i(16) / 255.0 }
      [red, green, blue].zip([0.2126, 0.7152, 0.0722]).sum do |channel, weight|
        linear = channel <= 0.03928 ? channel / 12.92 : ((channel + 0.055) / 1.055)**2.4
        linear * weight
      end
    end
  end
end
