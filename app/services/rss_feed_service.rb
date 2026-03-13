# frozen_string_literal: true

# Fetches and parses a single RSS feed URL, returning an array of item hashes.
# Enforces SSRF protections before making any HTTP requests.
class RssFeedService
  class UnsafeUrlError < StandardError; end
  class ParseError < StandardError; end

  MAX_ITEMS = 50
  OG_SCRAPE_LIMIT = 10
  FETCH_TIMEOUT = 10
  OG_IMAGE_CONTENT_TYPES = %w[image/jpeg image/png image/gif image/webp image/svg+xml].freeze

  # RFC-1918, loopback, and link-local address ranges that must not be fetched.
  BLOCKED_CIDRS = [
    IPAddr.new("127.0.0.0/8"),
    IPAddr.new("10.0.0.0/8"),
    IPAddr.new("172.16.0.0/12"),
    IPAddr.new("192.168.0.0/16"),
    IPAddr.new("169.254.0.0/16"),
    IPAddr.new("::1/128"),
    IPAddr.new("fc00::/7")
  ].freeze

  def initialize(rss_feed)
    @rss_feed = rss_feed
  end

  # Fetches and parses the feed, returning both the feed-level title and items.
  # Preferred entry point for sync operations that need both pieces of data.
  def fetch
    validate_url!(@rss_feed.url)
    raw_xml = fetch_url(@rss_feed.url)
    feed = parse_feed(raw_xml)
    { title: feed.title.to_s.strip.presence, items: extract_items(feed) }
  end

  # Returns an array of up to MAX_ITEMS item hashes ready for persistence.
  def fetch_items
    validate_url!(@rss_feed.url)
    raw_xml = fetch_url(@rss_feed.url)
    feed = parse_feed(raw_xml)
    extract_items(feed)
  end

  # Validates a URL is safe (public hostname, no SSRF vector).
  # Raises UnsafeUrlError if the URL resolves to a private/loopback address.
  def validate_url!(url)
    uri = URI.parse(url)

    unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)
      raise UnsafeUrlError, "URL must use HTTP or HTTPS scheme"
    end

    raise UnsafeUrlError, "URL host is missing" if uri.host.blank?

    resolved = IPSocket.getaddress(uri.host)
    ip = IPAddr.new(resolved)

    if BLOCKED_CIDRS.any? { |cidr| cidr.include?(ip) }
      raise UnsafeUrlError, "URL resolves to a private or reserved address: #{resolved}"
    end
  rescue SocketError
    raise UnsafeUrlError, "Unable to resolve host: #{uri&.host}"
  rescue IPAddr::InvalidAddressError
    raise UnsafeUrlError, "Invalid IP address encountered during SSRF check"
  end

  private

  def fetch_url(url)
    conn = Faraday.new do |f|
      f.options.timeout = FETCH_TIMEOUT
      f.options.open_timeout = FETCH_TIMEOUT
    end
    response = conn.get(url)
    raise ParseError, "Feed returned HTTP #{response.status}" unless response.success?

    response.body
  rescue Faraday::Error => e
    raise ParseError, "Failed to fetch feed: #{e.message}"
  end

  def parse_feed(xml)
    Feedjira.parse(xml)
  rescue Feedjira::NoParserAvailable
    raise ParseError, "URL does not appear to be a valid RSS or Atom feed"
  end

  def extract_items(feed)
    entries = Array(feed.entries).first(MAX_ITEMS)
    og_budget = OG_SCRAPE_LIMIT
    items = []

    entries.each do |entry|
      item = build_item_hash(entry)
      if item[:og_image_url].nil? && og_budget > 0
        item[:og_image_url] = scrape_og_image(item[:url])
        item[:og_fetched_at] = Time.current if item[:og_image_url].present?
        og_budget -= 1
      end
      items << item
    end

    items
  end

  def build_item_hash(entry)
    {
      guid: extract_guid(entry),
      url: entry.url.to_s,
      title: entry.title.to_s.strip.presence,
      description: extract_description(entry),
      og_image_url: extract_image(entry),
      og_fetched_at: nil,
      published_at: entry.published || entry.updated
    }
  end

  def extract_guid(entry)
    # Prefer the feed's own <guid>/<id>; fall back to URL so guid is never nil
    (entry.respond_to?(:entry_id) && entry.entry_id.present? ? entry.entry_id : entry.url).to_s
  end

  def extract_description(entry)
    (entry.summary || entry.content).to_s.then { |html| strip_html(html) }.presence
  end

  def extract_image(entry)
    # Check feedjira's image fields in priority order
    if entry.respond_to?(:image) && entry.image.present?
      return entry.image.to_s
    end

    if entry.respond_to?(:itunes_image) && entry.itunes_image.present?
      return entry.itunes_image.to_s
    end

    if entry.respond_to?(:enclosure) && entry.enclosure.present?
      enc = entry.enclosure
      type = enc.respond_to?(:type) ? enc.type.to_s : ""
      return enc.url.to_s if OG_IMAGE_CONTENT_TYPES.include?(type)
    end

    nil
  end

  def scrape_og_image(url)
    return nil if url.blank?

    validate_url!(url)
    conn = Faraday.new do |f|
      f.options.timeout = FETCH_TIMEOUT
      f.options.open_timeout = FETCH_TIMEOUT
    end
    response = conn.get(url)
    return nil unless response.success?

    doc = Nokogiri::HTML(response.body)
    doc.at_css('meta[property="og:image"]')&.[]("content").presence ||
      doc.at_css('meta[name="twitter:image"]')&.[]("content").presence
  rescue StandardError => e
    Rails.logger.debug("[RssFeedService] OG scrape failed for #{url}: #{e.message}")
    nil
  end

  def strip_html(html)
    Nokogiri::HTML(html).text.gsub(/\s+/, " ").strip
  end
end
