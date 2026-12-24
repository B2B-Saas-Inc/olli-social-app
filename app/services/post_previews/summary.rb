# frozen_string_literal: true

module PostPreviews
  # Who posted, where, and one picture, for lists of posts (the Feed and
  # analytics). The full likeness is Presenter's.
  class Summary
    INCLUDES = [:workspace, :user, { social_account: %i[user workspace] }].freeze

    # What each event's list entry shows, by event id, with the files and Feed
    # pictures read once for the whole list.
    def self.for(events)
      events = events.to_a
      ids = events.flat_map { |event| asset_ids(event).first(1) }
      assets = Asset.where(id: ids, workspace_id: events.map(&:workspace_id).uniq)
                    .includes(file_attachment: :blob, thumbnail_attachment: :blob).index_by(&:id)
      pictures = feed_pictures(events)
      events.to_h do |event|
        media = thumbnail(assets[asset_ids(event).first])
        [event.id, { posted_by: posted_by(event), media: media, feed_item_id: (pictures[event.id] unless media) }]
      end
    end

    # The account a post went out from. A post added by hand, such as a Reddit
    # post, has none, so the company or the person stands in for it.
    def self.posted_by(event)
      account = event.social_account
      if account
        { name: account.name, handle: account.handle, avatar_url: account.picture_url, account_type: account.account_type }
      elsif event.author_type == "organization"
        { name: event.workspace.name, handle: nil, avatar_url: PublicBlobUrl.for(event.workspace.logo_attachment),
          account_type: "organization" }
      elsif event.user
        { name: event.user.display_name.presence || event.user.full_name, handle: nil, avatar_url: event.user.photo_url,
          account_type: "personal" }
      end
    end

    def self.asset_ids(event)
      ids = event.media_items.is_a?(Array) ? Social::MediaList.asset_ids(event.media_items) : []
      ids.presence || [event.media_asset_id].compact
    end

    def self.thumbnail(asset)
      return unless asset&.file&.attached?

      video = Social::MediaRules.video?(asset.file.blob)
      picture = PublicBlobUrl.for(asset.thumbnail) || asset[:thumbnail_url].presence
      picture ||= PublicBlobUrl.for(asset.file) unless video
      { kind: video ? "video" : "image", thumbnail_url: picture }
    end

    # Posts whose only picture is the one the Feed copied.
    def self.feed_pictures(events)
      FeedItem.visible.with_attached_image
              .where(workspace_id: events.map(&:workspace_id).uniq, source_id: events.map(&:id))
              .filter_map { |item| [item.source_id, item.id] if item.image.attached? }.to_h
    end

    private_class_method :asset_ids, :thumbnail, :feed_pictures
  end
end
