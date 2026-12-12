# frozen_string_literal: true

# What a link's page says about itself (spec 11.3): title, description, site
# name, canonical address and picture. One reader for in-app clips, extension
# clips and the Feed's synced items.
#
# PublicWebFetch does the fetching: http and https only, every hop pinned to a
# checked public address (no private, loopback, link-local or metadata ranges),
# at most three redirects, no cookies or credentials. On top of that, a
# five-second budget, a 2 MB page cap and a 10 MB picture cap.
class LinkPreview
  include PublicWebFetch

  Result = Struct.new(:url, :canonical_url, :title, :description, :site_name, :image_url, :image_alt, keyword_init: true)
  Picture = Struct.new(:bytes, :content_type, :width, :height, keyword_init: true)

  PAGE_LIMIT = 2.megabytes
  IMAGE_LIMIT = 10.megabytes
  SECONDS = 5
  IMAGE_TYPES = LinkImage::IMAGE_TYPES
  HTML_TYPES = %w[text/html application/xhtml+xml].freeze
  MAX_PIXELS = 40_000_000
  ORIGINAL_EDGE = 2400
  CARD_WIDTH = 640
  NETWORK_ERRORS = [URI::Error, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError,
                    Net::HTTPBadResponse].freeze

  # Reads the page. Raises PublicWebFetch::Unavailable when it cannot.
  def read(url)
    raise Unavailable unless self.class.web_address?(url)

    page, bytes = Timeout.timeout(SECONDS) { download(URI.parse(url), PAGE_LIMIT, HTML_TYPES) }
    parse(page.to_s, Nokogiri::HTML(bytes))
  rescue *NETWORK_ERRORS
    raise Unavailable
  end

  # Builds a result from metadata a browser extension read off a page the
  # server could not open itself (14.3). The picture is still fetched here.
  def from_page_metadata(url, meta)
    meta = meta.to_h.stringify_keys
    Result.new(url: url, canonical_url: absolute(url, meta["canonical_url"]), title: clean(meta["title"], 300),
               description: clean(meta["description"], 1000), site_name: clean(meta["site_name"], 120),
               image_url: absolute(url, meta["image_url"]), image_alt: clean(meta["image_alt"], 300))
  end

  # Downloads and re-encodes a picture. Returns [original, card] Pictures, or
  # raises PublicWebFetch::Unavailable. Needs libvips, as Studio::FeedImage does.
  def pictures(image_url)
    raise Unavailable unless self.class.web_address?(image_url) && Assets::LinkPreviewJob.vips?

    _, bytes = Timeout.timeout(SECONDS * 2) { download(URI.parse(image_url), IMAGE_LIMIT, IMAGE_TYPES) }
    pictures_from_bytes(bytes)
  rescue Unavailable
    raise
  rescue *NETWORK_ERRORS
    raise Unavailable
  rescue StandardError => e
    # Vips is loaded only where libvips is installed, so its error is matched by name.
    raise unless e.class.name == "Vips::Error" # rubocop:disable Style/ClassEqualityComparison -- Vips may not be loaded

    raise Unavailable
  end

  # Re-encodes picture bytes as [original, card]. The bytes must be a picture
  # type and decode. Raises Unavailable; vips errors are the caller's to map.
  def pictures_from_bytes(bytes)
    raise Unavailable unless Assets::LinkPreviewJob.vips?
    raise Unavailable unless IMAGE_TYPES.include?(Marcel::MimeType.for(StringIO.new(bytes)))

    header = Vips::Image.new_from_buffer(bytes, "", access: :sequential)
    raise Unavailable if header.width * header.height > MAX_PIXELS

    [encode(Vips::Image.thumbnail_buffer(bytes, ORIGINAL_EDGE, height: ORIGINAL_EDGE, size: :down)),
     encode(Vips::Image.thumbnail_buffer(bytes, CARD_WIDTH, height: CARD_WIDTH * 4, size: :down))]
  end

  def self.web_address?(url)
    uri = URI.parse(url.to_s.strip)
    uri.is_a?(URI::HTTP) && uri.host.present? && url.to_s.bytesize <= 2048
  rescue URI::Error
    false
  end

  private

  def parse(page_url, doc)
    Result.new(
      url: page_url,
      canonical_url: absolute(page_url, doc.at_css('link[rel="canonical"]')&.[]("href")),
      title: clean(meta(doc, "og:title") || meta(doc, "twitter:title") || doc.at_css("title")&.text, 300),
      description: clean(meta(doc, "og:description") || meta(doc, "twitter:description") || meta(doc, "description"), 1000),
      site_name: clean(meta(doc, "og:site_name"), 120) || URI.parse(page_url).host.to_s.delete_prefix("www."),
      image_url: absolute(page_url, LinkImage::IMAGE_TAGS.lazy.filter_map { |sel, attr| doc.at_css(sel)&.[](attr)&.strip.presence }.first),
      image_alt: clean(meta(doc, "og:image:alt") || meta(doc, "twitter:image:alt"), 300)
    )
  end

  def meta(doc, name)
    doc.at_css(%(meta[property="#{name}"]))&.[]("content").presence ||
      doc.at_css(%(meta[name="#{name}"]))&.[]("content").presence
  end

  def clean(text, limit)
    text.to_s.gsub(/\s+/, " ").strip.presence&.slice(0, limit)
  end

  # An address from a page, made absolute against the page. Only web addresses.
  def absolute(base, href)
    return if href.blank?

    url = URI.join(base, href.to_s.strip).to_s
    url if self.class.web_address?(url)
  rescue URI::Error, ArgumentError
    nil
  end

  def encode(image)
    image = image.colourspace(:srgb) unless image.interpretation == :srgb
    if image.has_alpha?
      Picture.new(bytes: image.pngsave_buffer(strip: true), content_type: "image/png", width: image.width, height: image.height)
    else
      Picture.new(bytes: image.jpegsave_buffer(Q: 85, strip: true), content_type: "image/jpeg", width: image.width, height: image.height)
    end
  end
end
