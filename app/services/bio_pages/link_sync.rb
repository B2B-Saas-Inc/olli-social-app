# frozen_string_literal: true

module BioPages
  # Keeps a short link behind each link on a page, on the host the page is
  # served from. A link whose address changes gets a new short link, so each
  # address's clicks stay separate; the old one keeps redirecting to where it
  # went, for anyone who saved it. A page that moves to its own domain gets its
  # links made again on that domain.
  class LinkSync
    MAX_ATTEMPTS = 5

    def initialize(page)
      @page = page
    end

    # item: one item, or every link on the page.
    def call(item = nil)
      host = @page.host
      return if host.blank?

      items = item ? [item] : @page.items.links.to_a
      items.each { |each_item| ensure_link(each_item, host) }
    end

    # Gives every page's links the short links they should have. A page whose
    # links were made before it had a host to serve from has none, and its links
    # are left off the page until they do. Safe to run again; one page failing
    # does not stop the rest.
    def self.backfill
      BioPage.find_each do |page|
        new(page).call
      rescue StandardError => e
        Rails.logger.warn("[BioPages] Short links not repaired for page #{page.id}: #{e.class}")
      end
    end

    # The short link a visitor of this page reaches this item through.
    def self.for_item(item, host)
      ShortLink.where(bio_item_id: item.id, host: host, destination_url: item.url, disabled_at: nil).order(:created_at).first
    end

    private

    def ensure_link(item, host)
      return if item.url.blank? || item.disabled_reason.present?
      return if ShortLink.exists?(bio_item_id: item.id, host: host, destination_url: item.url)

      domain = @page.short_link_domain if host != Config.domain
      attempts = 0
      begin
        attempts += 1
        ShortLink.create!(workspace_id: item.workspace_id, bio_item: item, short_link_domain: domain, host: host,
                          code: ShortLinks::Codes.generate, destination_url: item.url, target_url: item.url, network: "bio")
      rescue ActiveRecord::RecordNotUnique
        retry if attempts < MAX_ATTEMPTS
        raise
      end
    end
  end
end
