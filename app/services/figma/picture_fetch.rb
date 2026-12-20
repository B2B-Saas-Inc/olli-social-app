# frozen_string_literal: true

module Figma
  # Downloads a picture from an address the Figma API returned, the way Studio
  # fetches any picture from the web: a checked public address, three redirects
  # at most, a byte cap and a time cap. Returns PNG or JPEG bytes, or nil.
  class PictureFetch
    include PublicWebFetch

    MAX_BYTES = 15.megabytes
    MAX_SECONDS = 20
    MAX_PIXELS = 40_000_000
    # Figma's file store does not always name the type, so the bytes decide.
    SENT_AS = %w[image/png image/jpeg image/gif image/webp application/octet-stream binary/octet-stream].freeze
    KEPT = %w[image/png image/jpeg].freeze
    READ = %w[image/png image/jpeg image/gif image/webp].freeze

    def self.call(url)
      new.call(url)
    end

    def call(url)
      return nil if url.blank? || url.to_s.bytesize > 4096

      bytes = Timeout.timeout(MAX_SECONDS) { download(URI.parse(url.to_s), MAX_BYTES, SENT_AS).last }
      as_png_or_jpeg(bytes)
    rescue PublicWebFetch::Unavailable, URI::Error, Timeout::Error, SocketError, SystemCallError, IOError,
           OpenSSL::SSL::SSLError, Net::HTTPBadResponse, Vips::Error
      nil
    end

    private

    def as_png_or_jpeg(bytes)
      type = Marcel::MimeType.for(StringIO.new(bytes))
      return nil unless READ.include?(type)

      image = Vips::Image.new_from_buffer(bytes, "")
      return nil if image.width * image.height > MAX_PIXELS

      KEPT.include?(type) ? bytes : image.pngsave_buffer(strip: true)
    end
  end
end
