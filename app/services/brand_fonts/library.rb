# frozen_string_literal: true

module BrandFonts
  # The fonts a workspace's brand kit can name, and where each comes from:
  #
  # - "upload": files the workspace uploaded (BrandFont), matched by family;
  # - "google": any family on Google Fonts (Catalog), including the twelve
  #   Studio has always offered.
  #
  # An upload wins over a Google family of the same name, so a workspace can
  # bring its own cut of a font Google also has.
  class Library
    # A Google family also says which weights it has and whether it has
    # italics, so a browser can ask Google for faces that exist.
    Font = Struct.new(:family, :source, :category, :weights, :italic, keyword_init: true) do
      def to_h
        { "family" => family, "source" => source, "category" => category, "weights" => weights, "italic" => italic }.compact
      end
    end

    # The stack a browser falls back to, by category: the font itself first,
    # then something every device has that looks close to it.
    SANS = 'system-ui,-apple-system,"Segoe UI",Roboto,Helvetica,Arial,sans-serif'
    SERIF = 'Georgia,"Times New Roman",serif'
    MONO = "ui-monospace,SFMono-Regular,Menlo,Consolas,monospace"
    FALLBACKS = { "serif" => SERIF, "monospace" => MONO }.freeze

    def self.fallback(category)
      FALLBACKS.fetch(category.to_s, SANS)
    end

    def initialize(workspace)
      @workspace = workspace
    end

    # The font a name stands for, or nil when there is no such font.
    def resolve(name)
      name = name.to_s.squish
      return nil if name.empty?

      upload = uploads.find { |font| font.family.casecmp?(name) }
      return Font.new(family: upload.family, source: "upload", category: upload.category) if upload

      entry = Catalog.find(name)
      return nil unless entry

      Font.new(family: entry["family"], source: "google", category: entry["category"], weights: entry["weights"],
               italic: entry["italic"])
    end

    # The workspace's uploaded files, family by family.
    def uploads
      @uploads ||= @workspace.brand_fonts.ordered.to_a
    end
  end
end
