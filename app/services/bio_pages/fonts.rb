# frozen_string_literal: true

module BioPages
  # A brand kit names its fonts from Studio's list. A page never loads a web
  # font (that would tell the font's host who visited), so each name becomes a
  # stack: the font itself if the visitor happens to have it, then a close
  # relative every device has.
  module Fonts
    SANS = 'system-ui,-apple-system,"Segoe UI",Roboto,Helvetica,Arial,sans-serif'
    SERIF = 'Georgia,"Times New Roman",serif'
    HEAVY = '"Arial Black","Helvetica Neue",Arial,sans-serif'
    CONDENSED = 'Impact,"Arial Narrow","Helvetica Neue",Arial,sans-serif'
    FAMILY = { "Playfair Display" => SERIF, "DM Serif Display" => SERIF, "Merriweather" => SERIF,
               "Archivo Black" => HEAVY, "Bebas Neue" => CONDENSED, "Oswald" => CONDENSED }.freeze

    def self.stack(name)
      font = Studio::TemplateSchema::FONTS.find { |known| known.casecmp?(name.to_s) }
      return SANS unless font

      "\"#{font}\",#{FAMILY.fetch(font, SANS)}"
    end
  end
end
