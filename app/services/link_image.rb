# frozen_string_literal: true

class LinkImage
  include PublicWebFetch

  IMAGE_TYPES = %w[image/jpeg image/png image/webp image/gif].freeze

  def fetch(url)
    Timeout.timeout(12) do
      page, doc = download_html(url)
      image = doc.at_css('meta[property="og:image"]')&.[]("content").presence ||
              doc.at_css('meta[name="twitter:image"]')&.[]("content").presence
      raise Unavailable unless image

      _, bytes = download(URI.join(page.to_s, image), 5.megabytes, IMAGE_TYPES)
      io = StringIO.new(bytes)
      type = Marcel::MimeType.for(io)
      raise Unavailable unless IMAGE_TYPES.include?(type)

      [io.tap(&:rewind), type]
    end
  rescue URI::Error, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::HTTPBadResponse
    raise Unavailable
  end
end
