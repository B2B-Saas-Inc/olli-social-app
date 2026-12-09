# frozen_string_literal: true

module Studio
  # The picture of an RSS item, for drawing into a Studio template. The browser
  # never loads the feed's own image address into the canvas: a cross-origin
  # picture would taint it and stop the export, and an address from a feed is
  # outside input. Olli fetches it once, here, and keeps a re-encoded copy on
  # the item.
  #
  # PublicWebFetch pins every hop to a checked public IPv4 address on the
  # default port (no private, loopback, link-local or metadata ranges), sends
  # no cookies or credentials, follows at most three redirects and caps each
  # read at 3 seconds. On top of that: one image type list, a byte cap, an
  # overall time cap, a pixel cap, and vips must decode it.
  class FeedImage
    include PublicWebFetch

    class Unavailable < StandardError; end

    IMAGE_TYPES = %w[image/jpeg image/png image/webp image/gif].freeze
    MAX_BYTES = 8.megabytes
    MAX_SECONDS = 10
    MAX_PIXELS = 40_000_000
    MAX_EDGE = 2400
    MAX_URL = 2048
    # A picture that could not be fetched is not tried again for a while, so a
    # broken feed image does not cost a request on every preview.
    RETRY_AFTER = 15.minutes

    def initialize(item)
      @item = item
    end

    # The stored copy, fetching it first if needed. Raises Unavailable.
    def blob
      return @item.studio_image.blob if @item.studio_image.attached?

      url = @item.og_image_url.to_s.strip
      raise Unavailable, "This item has no picture." if url.blank?
      raise Unavailable, "The picture could not be fetched just now." if Rails.cache.read(failure_key)

      bytes, type = encode(fetch(url))
      @item.studio_image.attach(io: StringIO.new(bytes), filename: "rss-item-#{@item.id}.#{type.split("/").last}",
                                content_type: type)
      @item.studio_image.blob
    rescue Unavailable
      raise
    rescue PublicWebFetch::Unavailable, URI::Error, Timeout::Error, SocketError, SystemCallError, IOError,
           OpenSSL::SSL::SSLError, Net::HTTPBadResponse
      Rails.cache.write(failure_key, true, expires_in: RETRY_AFTER)
      raise Unavailable, "The picture could not be fetched."
    end

    private

    def fetch(url)
      raise PublicWebFetch::Unavailable if url.bytesize > MAX_URL

      Timeout.timeout(MAX_SECONDS) do
        uri = URI.parse(url)
        uri = URI.join(@item.url.to_s, url) if uri.relative? && @item.url.present?
        _, bytes = download(uri, MAX_BYTES, IMAGE_TYPES)
        bytes
      end
    end

    # The server's Content-Type is a claim; the bytes must agree, and vips must
    # be able to decode them. Returns [bytes, content_type]: a JPEG, or a PNG
    # when the picture has transparency, at most MAX_EDGE pixels on its long side.
    def encode(bytes)
      type = Marcel::MimeType.for(StringIO.new(bytes))
      raise PublicWebFetch::Unavailable unless IMAGE_TYPES.include?(type)
      raise PublicWebFetch::Unavailable unless Assets::LinkPreviewJob.vips?

      header = Vips::Image.new_from_buffer(bytes, "", access: :sequential)
      raise PublicWebFetch::Unavailable if header.width * header.height > MAX_PIXELS

      image = Vips::Image.thumbnail_buffer(bytes, MAX_EDGE, height: MAX_EDGE, size: :down)
      image = image.colourspace(:srgb) unless image.interpretation == :srgb
      return [image.pngsave_buffer(strip: true), "image/png"] if image.has_alpha?

      [image.jpegsave_buffer(Q: 88, strip: true), "image/jpeg"]
    rescue Vips::Error
      raise PublicWebFetch::Unavailable
    end

    def failure_key
      "studio:feed_image_failed:#{@item.id}:#{Digest::SHA256.hexdigest(@item.og_image_url.to_s)[0, 16]}"
    end
  end
end
