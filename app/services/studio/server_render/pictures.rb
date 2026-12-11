# frozen_string_literal: true

module Studio
  class ServerRender
    # The decoded pictures a drawing needs, by image key as fill.ts names them:
    # a Library asset id, "feed:<item id>" for an RSS item's picture, or
    # "url:<address>" for one fetched from a plain address. A picture that is
    # not there (or not this workspace's, or will not decode) is nil, and its
    # layer draws nothing, as in the browser's export.
    class Pictures
      def initialize(workspace)
        @workspace = workspace
        @decoded = {}
        @fetched = {}
      end

      # Keeps the bytes of a picture fetched from +url+, under its image key.
      def keep(url, bytes)
        @fetched["url:#{url}"] = bytes
        "url:#{url}"
      end

      def [](key)
        return nil if key.blank?

        @decoded.fetch(key) { @decoded[key] = decode(bytes_for(key)) }
      end

      private

      def bytes_for(key)
        return @fetched[key] if key.start_with?("url:")
        return feed_bytes(key.delete_prefix("feed:")) if key.start_with?("feed:")

        asset = @workspace.assets.asset_type_image.find_by(id: key)
        asset&.file&.attached? ? asset.file.download : nil
      rescue ActiveStorage::FileNotFoundError, ActiveRecord::StatementInvalid
        nil
      end

      def feed_bytes(id)
        item = @workspace.rss_feed_items.find_by(id: id)
        item && FeedImage.new(item).blob.download
      rescue FeedImage::Unavailable
        nil
      end

      def decode(bytes)
        return nil if bytes.blank?

        image = Vips::Image.new_from_buffer(bytes, "").autorot
        image = image.colourspace(:srgb) unless image.interpretation == :srgb
        image = image.bandjoin(255) unless image.has_alpha?
        image.format == :uchar ? image : image.cast(:uchar)
      rescue Vips::Error
        nil
      end
    end
  end
end
