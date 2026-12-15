# frozen_string_literal: true

# Fetches and parses a single RSS feed URL, returning an array of item hashes.
# Enforces SSRF protections before making any HTTP requests.
class RssFeedService
  include SsrfGuard

  # Alias so existing callers referencing RssFeedService::UnsafeUrlError continue to work.
  UnsafeUrlError = SsrfGuard::UnsafeUrlError
  class ParseError < StandardError; end

  MAX_ITEMS = 50
  OG_SCRAPE_LIMIT = 10
  FETCH_TIMEOUT = 10
  MAX_REDIRECTS = 3
  REDIRECT_STATUSES = [301, 302, 303, 307, 308].freeze
  OG_IMAGE_CONTENT_TYPES = %w[image/jpeg image/png image/gif image/webp image/svg+xml].freeze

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

  private

  # Follows up to MAX_REDIRECTS redirects (a feed that moved to www, https or
  # a new path), checking every address it is sent to with the SSRF guard.
  def fetch_url(url, redirects_left = MAX_REDIRECTS)
    response = connection.get(url)
    if REDIRECT_STATUSES.include?(response.status)
      location = response.headers["location"].presence
      raise ParseError, "Feed returned HTTP #{response.status} with no new address" unless location
      raise ParseError, "Feed redirected too many times" unless redirects_left.positive?

      next_url = URI.join(url, location).to_s
      validate_url!(next_url)
      return fetch_url(next_url, redirects_left - 1)
    end
    raise ParseError, "Feed returned HTTP #{response.status}" unless response.success?

    response.body
  rescue Faraday::Error => e
    raise ParseError, "Failed to fetch feed: #{e.message}"
  rescue URI::InvalidURIError
    raise ParseError, "Feed redirected to an address that could not be read"
  end

  def connection
    @connection ||= Faraday.new do |f|
      f.options.timeout = FETCH_TIMEOUT
      f.options.open_timeout = FETCH_TIMEOUT
    end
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
      author: extract_author(entry),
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

  # <author>, <dc:creator> or Atom's <author><name>. RSS 2.0 <author> is often
  # "email (Name)": keep the name when there is one.
  def extract_author(entry)
    return nil unless entry.respond_to?(:author)

    author = entry.author.to_s.strip
    author = Regexp.last_match(1).strip if author =~ /\A\S+@\S+\s*\((.+)\)\z/
    author.presence&.slice(0, 255)
  end

  def extract_image(entry)
    # Check feedjira's image fields in priority order
    return entry.image.to_s if entry.respond_to?(:image) && entry.image.present?

    return entry.itunes_image.to_s if entry.respond_to?(:itunes_image) && entry.itunes_image.present?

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
  rescue SsrfGuard::UnsafeUrlError, Faraday::Error, Nokogiri::XML::SyntaxError => e
    Rails.logger.debug { "[RssFeedService] OG scrape failed for #{url}: #{e.message}" }
    nil
  end

  def strip_html(html)
    Nokogiri::HTML(html).text.gsub(/\s+/, " ").strip
  end
end
