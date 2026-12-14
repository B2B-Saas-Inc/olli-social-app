# frozen_string_literal: true

module BioPages
  # A page as the app's API shows it: the page, its items in order, where it
  # lives, and what the plan allows.
  class Presenter
    # admin: the viewer edits the page, so the form's webhook and sign-up count are included.
    def initialize(page, items: nil, admin: false)
      @page = page
      @items = items
      @admin = admin
    end

    def as_json(*)
      workspace = @page.workspace
      { id: @page.id, handle: @page.handle, status: @page.status, display_name: @page.display_name, bio: @page.bio,
        theme: { preset: @page.theme_preset, shape: @page.theme_shape, button_style: @page.theme_button_style,
                 icon_style: @page.theme_icon_style, show_logo: @page.show_logo? },
        brand: brand, noindex: @page.noindex?,
        avatar_asset_id: @page.avatar_asset_id, avatar_url: avatar_url,
        short_link_domain_id: @page.short_link_domain_id, url: @page.url, custom_domain: @page.custom_domain?,
        live: @page.live?, disabled_reason: @page.disabled_reason,
        footer: Access.footer_required?(workspace), form: @page.signup_form.as_json(admin: @admin),
        limits: { max_links: Access.link_limit(workspace), scheduling: Access.scheduling?(workspace),
                  analytics_days: Access.analytics_days(workspace) },
        items: (@items || @page.items).map { |item| item_json(item) } }
    end

    private

    # The company's brand as this page would draw it, so the app's preview
    # shows the real colours without working them out again.
    def brand
      kit = @page.brand_kit
      { configured: kit["configured"], logo_url: kit["logo_url"], fonts: kit["fonts"],
        font_sources: kit["font_sources"], colors: BioPages::Themes.from_palette(kit["palette"]) }
    end

    def avatar_url
      asset = @page.avatar_asset
      PublicBlobUrl.for(asset.file) if asset&.file&.attached?
    end

    def item_json(item)
      { id: item.id, kind: item.kind, title: item.title, url: item.url, network: item.network, position: item.position,
        enabled: item.enabled, highlighted: item.highlighted, starts_at: item.starts_at, ends_at: item.ends_at,
        disabled_reason: item.disabled_reason, visible: item.visible_at? }
    end
  end
end
