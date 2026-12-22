# frozen_string_literal: true

module Feed
  # Every change to the Feed, for the REST controller and the Avatar alike, so
  # a rule lives in one place (spec 13.2). Permission checks are the caller's,
  # through FeedItemPolicy; this class decides what each action does.
  class Items
    class Duplicate < StandardError
      attr_reader :item

      def initialize(item)
        @item = item
        super("This link is already in the feed.")
      end
    end

    class Invalid < StandardError; end

    def initialize(workspace:, user: nil)
      @workspace = workspace
      @user = user
    end

    # A link clipped in the app or from the extension (6.4, 6.6, 14.2). An
    # admin's clip is approved at once; anyone else's waits. A second clip of a
    # waiting link adds its quote and note to the waiting item; a second clip of
    # an approved one raises Duplicate. image_url is a picture the person chose
    # on the page ("Clip image"); like any picture, it is fetched and stored
    # here by Feed::ImageJob, never shown from its source.
    def clip!(url:, quote: nil, note: nil, origin: "app", page_metadata: nil, image_url: nil)
      url = url.to_s.strip
      raise Invalid, "Enter a web address that starts with http:// or https://." unless LinkPreview.web_address?(url)

      quote = quote.to_s.strip.presence
      note = note.to_s.strip.presence
      raise Invalid, "The quote can be at most #{FeedItem::QUOTE_LIMIT} characters." if quote && quote.length > FeedItem::QUOTE_LIMIT
      raise Invalid, "The note can be at most #{FeedItem::NOTE_LIMIT} characters." if note && note.length > FeedItem::NOTE_LIMIT

      preview = preview_for(url, page_metadata)
      canonical = CanonicalUrl.call(preview&.canonical_url || url)
      existing = find_visible(canonical, url)
      return add_to_waiting(existing, quote, note) if existing&.pending?
      raise Duplicate, existing if existing

      admin = admin?
      chosen_image = image_url.to_s.strip if LinkPreview.web_address?(image_url.to_s.strip)
      item = @workspace.feed_items.create!(
        source_type: "clip", url: preview&.url || url, canonical_url: canonical,
        title: preview&.title, site_name: preview&.site_name || host(url), description: preview&.description,
        image_source_url: chosen_image || preview&.image_url, image_alt: (preview&.image_alt unless chosen_image),
        quote: quote, note: note, clip_origin: origin,
        status: admin ? "approved" : "pending", submitted_by: @user,
        approved_by: (@user if admin), approved_at: (Time.current if admin)
      )
      after_create(item)
      item
    rescue ActiveRecord::RecordNotUnique
      existing = find_visible(canonical, url)
      raise Duplicate, existing if existing&.approved?
      return add_to_waiting(existing, quote, note) if existing

      raise
    end

    def approve!(item)
      return item if item.approved?

      item.update!(status: "approved", approved_by: @user, approved_at: Time.current,
                   dismissed_by: nil, dismissed_at: nil)
      tell_clipper(item, "feed_item_approved", "Your clip is in the feed", "#{label(item)} was approved to share.")
      item
    end

    def dismiss!(item)
      return item if item.dismissed?

      was_pending = item.pending?
      item.update!(status: "dismissed", dismissed_by: @user, dismissed_at: Time.current, pinned_by: nil, pinned_at: nil)
      if was_pending && item.submitted_by_id != @user&.id
        tell_clipper(item, "feed_item_dismissed", "Your clip was dismissed", "#{label(item)} was not added to the feed.")
      end
      item
    end

    # Brings back a dismissed item within 30 days, as approved. Refused when the
    # same link has been added again since.
    def restore!(item)
      raise Invalid, "Only a dismissed item can be restored." unless item.dismissed?
      if item.dismissed_at < FeedItem::RESTORE_WINDOW.ago
        raise Invalid, "Items can be restored for #{FeedItem::RESTORE_WINDOW.inspect} after they are dismissed."
      end

      other = @workspace.feed_items.visible.where.not(id: item.id).find_by(canonical_url: item.canonical_url)
      raise Duplicate, other if other

      item.update!(status: "approved", approved_by: @user, approved_at: Time.current, dismissed_by: nil, dismissed_at: nil)
      item
    end

    def pin!(item)
      raise Invalid, "Only an approved item can be pinned." unless item.approved?

      item.update!(pinned_by: @user, pinned_at: Time.current) unless item.pinned?
      item
    end

    def unpin!(item)
      item.update!(pinned_by: nil, pinned_at: nil) if item.pinned?
      item
    end

    # A post published on a connected account (12.1): company page posts are
    # approved unless the setting says otherwise; members' posts wait unless it
    # says otherwise. Called once the post is live; repeat calls do nothing.
    #
    # A post from a network without accounts (Reddit) is added by a member: an
    # admin's is approved at once, and a clip of the same link becomes the post.
    def sync_post!(event, image_url: nil)
      account = event.social_account
      by_hand = CalendarEvent::IMPORT_ONLY_PLATFORMS.include?(event.platform)
      return unless (account || by_hand) && event.status_published?

      company = (account ? account.account_type : event.author_type).to_s == "organization"
      synced = @workspace.feed_items.find_by(source_type: %w[company_post member_post], source_id: event.id)
      # The member may have corrected whose post it is.
      synced.update!(source_type: company ? "company_post" : "member_post") if synced && by_hand
      return if synced

      settings = Settings.new(@workspace)
      approved = company ? settings["approve_company_posts"] : !settings["hold_member_posts"]
      approved ||= admin? if by_hand
      url = event.external_post_url.presence || "olli:calendar_event:#{event.id}"
      canonical = CanonicalUrl.call(url)
      existing = @workspace.feed_items.visible.find_by(canonical_url: canonical)
      return (turn_clip_into_post(existing, event, company, approved) if by_hand && existing.clip?) if existing

      item = @workspace.feed_items.create!(
        source_type: company ? "company_post" : "member_post", source_id: event.id,
        url: url, canonical_url: canonical, body_text: event.content.to_s.slice(0, 10_000),
        title: (event.title.presence unless event.title == event.content), site_name: account ? account.name : reddit_name(event),
        image_source_url: image_url,
        submitted_by: (event.user unless company), status: approved ? "approved" : "pending",
        approved_at: (Time.current if approved)
      )
      attach_post_media(item, event)
      after_create(item)
      item
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    # A new item on an RSS feed an admin connected (12.1).
    def sync_rss!(rss_item)
      canonical = CanonicalUrl.call(rss_item.url)
      return if @workspace.feed_items.visible.exists?(canonical_url: canonical)
      return if @workspace.feed_items.exists?(source_type: "rss_item", source_id: rss_item.id)

      held = Settings.new(@workspace)["hold_rss_items"]
      item = @workspace.feed_items.create!(
        source_type: "rss_item", source_id: rss_item.id, url: rss_item.url, canonical_url: canonical,
        title: rss_item.title, description: rss_item.description.to_s.slice(0, 1000).presence,
        site_name: rss_item.rss_feed&.name.presence || host(rss_item.url), image_source_url: rss_item.og_image_url,
        status: held ? "pending" : "approved", approved_at: (Time.current unless held)
      )
      after_create(item)
      item
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    # Reads a link without saving anything, for the clip form (6.6).
    def preview(url, page_metadata: nil)
      url = url.to_s.strip
      raise Invalid, "Enter a web address that starts with http:// or https://." unless LinkPreview.web_address?(url)

      result = preview_for(url, page_metadata)
      raise Invalid, "That page could not be read. You can still clip it." unless result

      canonical = CanonicalUrl.call(result.canonical_url || url)
      { preview: result, existing: find_visible(canonical, url) }
    end

    private

    def admin?
      @user && FeedItemPolicy.new(@user, FeedItem.new(workspace: @workspace)).approve?
    end

    def find_visible(canonical, url)
      @workspace.feed_items.visible.find_by(canonical_url: [canonical, CanonicalUrl.call(url)].uniq)
    end

    def preview_for(url, page_metadata)
      LinkPreview.new.read(url)
    rescue PublicWebFetch::Unavailable
      LinkPreview.new.from_page_metadata(url, page_metadata) if page_metadata.present?
    end

    def add_to_waiting(item, quote, note)
      return item unless quote || note

      clips = Array(item.additional_clips) + [{ "user_id" => @user&.id, "quote" => quote, "note" => note,
                                                "at" => Time.current.iso8601 }]
      item.update!(additional_clips: clips)
      item
    end

    def after_create(item)
      Feed::ImageJob.perform_later(item.id) if item.image_source_url.present?
      Feed::PendingNotice.new(@workspace).item_waiting if item.pending?
    end

    def turn_clip_into_post(item, event, company, approved)
      item.assign_attributes(source_type: company ? "company_post" : "member_post", source_id: event.id,
                             body_text: event.content.to_s.slice(0, 10_000))
      item.assign_attributes(status: "approved", approved_by: @user, approved_at: Time.current) if approved && item.pending?
      item.save!
      item
    end

    def reddit_name(event)
      PostImports::RedditPost.address(event.external_post_url)&.community || "Reddit"
    end

    # A post's own picture comes first (6.3): its first image, if stored here.
    def attach_post_media(item, event)
      asset = event.media_asset || Array(event.try(:media_assets)).first
      return unless asset.respond_to?(:file) && asset.file.attached? && asset.file.content_type.to_s.start_with?("image/")

      Feed::ImageJob.perform_later(item.id, asset.file.blob.id)
    rescue StandardError => e
      Rails.logger.warn("[Feed::Items] Post picture skipped for #{item.id}: #{e.class}")
    end

    def tell_clipper(item, type, title, body)
      return unless item.clip? && item.submitted_by && item.submitted_by_id != @user&.id

      NotificationService.new(workspace: @workspace).notify(
        user: item.submitted_by, title: title, body: body, notification_type: type,
        link: "/feed", metadata: { feed_item_id: item.id }
      )
    rescue StandardError => e
      Rails.logger.warn("[Feed::Items] Notice to clipper failed for #{item.id}: #{e.class}")
    end

    def label(item)
      item.title.present? ? "\"#{item.title.truncate(80)}\"" : host(item.url)
    end

    def host(url)
      URI.parse(url).host.to_s.delete_prefix("www.").presence
    rescue URI::Error
      nil
    end
  end
end
