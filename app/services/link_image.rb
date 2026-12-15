# frozen_string_literal: true

# Downloads the preview image a web page names (og:image and its relatives).
# PublicWebFetch pins each hop to a checked public address and caps time and size.
class LinkImage
  include PublicWebFetch

  IMAGE_TYPES = %w[image/jpeg image/png image/webp image/gif].freeze

  # Where pages name their preview image, in the order sites usually fill them in.
  IMAGE_TAGS = [
    ['meta[property="og:image"]', "content"],
    ['meta[property="og:image:secure_url"]', "content"],
    ['meta[property="og:image:url"]', "content"],
    ['meta[name="twitter:image"]', "content"],
    ['meta[name="twitter:image:src"]', "content"],
    ['meta[property="twitter:image"]', "content"],
    ['link[rel="image_src"]', "href"]
  ].freeze

  def fetch(url)
    Timeout.timeout(12) do
      page, doc = download_html(url)
      image = image_address(doc)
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

  private

  def image_address(doc)
    IMAGE_TAGS.lazy.filter_map { |selector, attribute| doc.at_css(selector)&.[](attribute)&.strip.presence }.first
  end
end
