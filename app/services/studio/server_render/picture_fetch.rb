# frozen_string_literal: true

module Studio
  class ServerRender
    # A picture from a web address, for a template filled from plain fields
    # (a webhook, not an RSS item). Fetched the way Studio::FeedImage fetches
    # an item's picture: a checked public address, three redirects at most, a
    # byte cap and a time cap, and vips must decode it.
    class PictureFetch
      include PublicWebFetch

      MAX_SECONDS = 10

      # The picture's bytes, or nil when it cannot be fetched or is not an image.
      def self.call(url)
        new.call(url)
      end

      def call(url)
        url = url.to_s.strip
        return nil if url.empty? || url.bytesize > FeedImage::MAX_URL

        bytes = Timeout.timeout(MAX_SECONDS) { download(URI.parse(url), FeedImage::MAX_BYTES, FeedImage::IMAGE_TYPES).last }
        decodable?(bytes) ? bytes : nil
      rescue PublicWebFetch::Unavailable, URI::Error, Timeout::Error, SocketError, SystemCallError, IOError,
             OpenSSL::SSL::SSLError, Net::HTTPBadResponse
        nil
      end

      private

      def decodable?(bytes)
        return false unless FeedImage::IMAGE_TYPES.include?(Marcel::MimeType.for(StringIO.new(bytes)))

        image = Vips::Image.new_from_buffer(bytes, "", access: :sequential)
        image.width * image.height <= FeedImage::MAX_PIXELS
      rescue Vips::Error
        false
      end
    end
  end
end
