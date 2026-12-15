# frozen_string_literal: true

require "erb"

module BioPages
  # Turns a page into one self-contained HTML document: no scripts, no external
  # stylesheet or tracking, and fonts only from the page's own domain. Every value is
  # escaped. The links carry %%S%% where the visitor's source goes
  # (?s=instagram), filled in per request so the rendered page can be cached.
  class Renderer
    SOURCE_MARK = "%%S%%"
    TEMPLATE = ERB.new(Rails.root.join("app/views/bio_pages/page.html.erb").read, trim_mode: "-")

    Rendered = Struct.new(:html, :next_change_at, :noindex, keyword_init: true)
    Entry = Struct.new(:item, :href, :thumb_url)

    include ERB::Util

    def initialize(page, now: Time.current)
      @page = page
      @now = now
      @workspace = page.workspace
    end

    def call
      Rendered.new(html: TEMPLATE.result(binding), next_change_at: next_change_at, noindex: noindex?)
    end

    private

    attr_reader :page

    def colors
      @colors ||= page.theme_colors
    end

    # How a link button of the page's style is drawn.
    def button
      @button ||= Themes.button(colors, page.theme_button_style)
    end

    # How a link that stands out is drawn.
    def highlight
      @highlight ||= Themes.highlight(colors, page.theme_button_style)
    end

    def icon_style
      page.theme_icon_style
    end

    # A page in the brand uses the kit's fonts, served from the page's own
    # domain, each followed by a close system font (Fonts).
    def heading_font
      font = page.theme_font_sources["heading"]
      Fonts.stack(font&.dig("family"), font&.dig("category"))
    end

    def body_font
      font = page.theme_font_sources["body"]
      Fonts.stack(font&.dig("family"), font&.dig("category"))
    end

    def font_faces
      Fonts.faces_css(@workspace, page.theme_font_sources)
    end

    # The hover tint of an outlined button.
    def tint
      Themes.tint(colors)
    end

    def radius
      Themes.radius(page.theme_shape)
    end

    def title
      page.display_name.presence || page.handle
    end

    def description
      page.bio.presence || "Links from #{title}"
    end

    def canonical
      page.url
    end

    def noindex?
      page.noindex? || new_page?
    end

    # A page's first week is kept out of search results, so a throwaway page
    # doesn't reach them before anyone has looked at it.
    def new_page?
      page.published_at.present? && page.published_at > 7.days.ago && !paid?
    end

    def paid?
      !Access.footer_required?(@workspace)
    end

    def footer?
      Access.footer_required?(@workspace)
    end

    def avatar_url
      asset = page.avatar_asset
      return unless asset&.file&.attached?

      PublicBlobUrl.for(asset.file)
    end

    # The company's logo stands in until the page has a picture of its own.
    def logo_url
      return if avatar_url || !page.show_logo?

      page.brand_kit["logo_url"]
    end

    def og_image
      avatar_url || logo_url
    end

    def icon(network)
      Icons.svg(network)
    end

    # The class that gives an icon its network's colour, for that style only.
    def brand_class(entry)
      network = entry.item.network
      icon_style == "brand" && Icons::NETWORKS.include?(network) ? %( class="b-#{network}") : ""
    end

    # What each network's own-colour icon needs, for the networks on this page.
    def brand_icon_css
      socials.map { |entry| entry.item.network }.uniq.select { |network| Icons::NETWORKS.include?(network) }.map do |network|
        ".b-#{network}{background:#{Icons.brand_color(network)};color:#{Icons.glyph_on_brand(network)}}"
      end.join("\n")
    end

    def visible_items
      @visible_items ||= page.items.includes(:thumbnail_asset).select { |item| item.visible_at?(@now) }
    end

    def short_links
      @short_links ||= ShortLink.where(bio_item_id: visible_items.map(&:id), host: page.host, disabled_at: nil)
                                .order(:created_at).group_by(&:bio_item_id)
    end

    # Headers, then links and social icons, as they are ordered. A link with no
    # short link yet (the page has no host) is left off.
    def entries
      @entries ||= visible_items.filter_map do |item|
        next Entry.new(item) if item.kind_header?

        code = short_links.dig(item.id, -1)&.code
        next unless code

        Entry.new(item, href(code), thumbnail(item))
      end
    end

    def href(code)
      path = page.custom_domain? ? "/#{code}" : "/#{page.handle}/#{code}"
      "#{path}#{SOURCE_MARK}"
    end

    def thumbnail(item)
      asset = item.thumbnail_asset
      return unless asset&.asset_type_image? && asset.file.attached?

      PublicBlobUrl.for(asset.file)
    end

    def socials
      entries.select { |entry| entry.item.kind_social? }
    end

    def groups
      entries.reject { |entry| entry.item.kind_social? }
    end

    def signup
      @signup ||= page.signup_form
    end

    def signup_path
      page.custom_domain? ? "/subscribe" : "/#{page.handle}/subscribe"
    end

    def report_path
      page.custom_domain? ? "/report" : "/#{page.handle}/report"
    end

    def footer_url
      "#{Config.marketing_url}/link-in-bio?utm_source=bio&utm_medium=referral&utm_campaign=free_footer"
    end

    def privacy_url
      "#{Config.marketing_url}/privacy"
    end

    def network_name(network)
      Icons.label(network)
    end

    def json_ld
      same_as = socials.filter_map { |entry| entry.item.url if entry.item.network != "email" }
      data = { "@context" => "https://schema.org", "@type" => "ProfilePage", "name" => title, "url" => canonical,
               "mainEntity" => { "@type" => "Person", "name" => title, "description" => description, "sameAs" => same_as } }
      JSON.generate(data).gsub("<", "\\u003c").gsub(">", "\\u003e").gsub("&", "\\u0026")
    end

    # When something on the page next appears or disappears.
    def next_change_at
      times = page.items.flat_map { |item| [item.starts_at, item.ends_at] }.compact.select { |time| time > @now }
      times.min
    end
  end
end
