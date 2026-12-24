# frozen_string_literal: true

module PostPreviews
  # What a post will look like in its network's feed, as one JSON-ready hash.
  # The signed-in preview and the shared link both render it, so it holds only
  # what the post itself shows: no ids, no workspace, no people.
  class Presenter
    PLATFORMS = %w[linkedin twitter facebook instagram threads bluesky youtube].freeze
    # Captions on these do not turn a link into a card.
    NO_LINK_CARD = %w[instagram youtube].freeze
    LINK_CACHE_FOR = 1.day
    LINK_MISS_CACHE_FOR = 1.hour
    LINK_TIMEOUT = 3

    def initialize(event)
      @event = event
    end

    def as_json(*)
      {
        platform: platform,
        status: @event.status,
        scheduled_for: @event.scheduled_for&.iso8601,
        published_at: @event.published_at&.iso8601,
        content: text(@event.content),
        thread_replies: Array(@event.thread_replies).map { |reply| reply_text(reply) },
        external_post_url: (@event.external_post_url if @event.status_published?),
        account: account,
        media: media,
        link_preview: media.empty? ? link_preview : nil,
        youtube: youtube
      }
    end

    private

    def platform
      @event.platform if PLATFORMS.include?(@event.platform)
    end

    # The post's words as the network will show them: each tag as the name it
    # shows, and on the Free plan the line that says it was sent with Olli,
    # as Social::Publishers::Base#text adds it.
    def text(content)
      Social::Signoff.apply(Mentions::Renderer.display(content), @event.workspace)
    end

    # A thread reply as it goes out: the publishers add the Olli line to the
    # post only, never to its replies (Social::Publishers::Twitter#replies).
    def reply_text(reply)
      Mentions::Renderer.display(reply)
    end

    def account
      account = @event.social_account
      return unless account

      { name: account.name, handle: account.handle, avatar_url: account.picture_url,
        account_type: account.account_type, platform: account.platform }
    end

    def media
      @media ||= @event.media_assets.each_with_index.filter_map do |asset, index|
        next unless asset.file.attached?

        video = Social::MediaRules.video?(asset.file.blob)
        size = asset.dimensions
        {
          kind: video ? "video" : "image",
          url: PublicBlobUrl.for(asset.file),
          thumbnail_url: (PublicBlobUrl.for(asset.thumbnail) || asset[:thumbnail_url] if video),
          alt_text: (@event.alt_text_for(asset.id) || (@event.publishing_alt_text if index.zero?)).presence,
          width: size[:width], height: size[:height]
        }
      end
    end

    def youtube
      return unless @event.platform == "youtube"

      # The description is the post's text, rendered as the YouTube publisher sends it.
      { title: @event.title, description: text(@event.content) }
    end

    # The first link's card, from what the workspace already holds, else from
    # the page itself (kept for a day, and read in a few seconds at most).
    def link_preview
      return if NO_LINK_CARD.include?(@event.platform)

      url = ShortLinks::Links.find(@event.content).first&.url
      return unless url && LinkPreview.web_address?(url)

      stored_card(url) || fetched_card(url)
    end

    def stored_card(url)
      item = @event.workspace.feed_items.where(canonical_url: url).or(@event.workspace.feed_items.where(url: url))
                   .where.not(status: "dismissed").first
      return card(url, item.title, item.description, item.image_source_url, item.site_name) if item&.title.present?

      asset = @event.workspace.assets.asset_type_link.find_by(url: url)
      return unless asset

      card(url, asset.name, nil, PublicBlobUrl.for(asset.thumbnail) || asset[:thumbnail_url], nil)
    end

    def fetched_card(url)
      key = "post_previews/link/#{Digest::SHA256.hexdigest(url)}"
      found = Rails.cache.read(key)
      return found.presence&.symbolize_keys if found

      result = Timeout.timeout(LINK_TIMEOUT) { LinkPreview.new.read(url) }
      value = card(url, result.title, result.description, result.image_url, result.site_name)
      Rails.cache.write(key, value || {}, expires_in: value ? LINK_CACHE_FOR : LINK_MISS_CACHE_FOR)
      value
    rescue PublicWebFetch::Unavailable, Timeout::Error
      Rails.cache.write(key, {}, expires_in: LINK_MISS_CACHE_FOR)
      nil
    end

    def card(url, title, description, image_url, site_name)
      return if title.blank? && description.blank? && image_url.blank?

      { url: url, title: title.presence, description: description.presence, image_url: image_url.presence,
        site_name: site_name.presence || URI.parse(url).host.to_s.delete_prefix("www.") }
    rescue URI::Error
      nil
    end
  end
end
