# frozen_string_literal: true

require "net/http"
require "timeout"

# Pin the checked address for every hop. Never forward cookies, credentials or
# proxy settings from the API process. Limit both network time and body size.
class LinkImage
  class Unavailable < StandardError; end

  BLOCKED = (SsrfGuard::BLOCKED_CIDRS + %w[
    0.0.0.0/8 100.64.0.0/10 192.0.0.0/24 192.0.2.0/24 192.88.99.0/24
    198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4
  ].map { |cidr| IPAddr.new(cidr) }).freeze
  IMAGE_TYPES = %w[image/jpeg image/png image/webp image/gif].freeze

  def fetch(url)
    Timeout.timeout(12) do
      raise Unavailable unless url.is_a?(String) && url.bytesize <= 4096

      page, html = download(URI.parse(url), 512.kilobytes, %w[text/html application/xhtml+xml])
      doc = Nokogiri::HTML(html)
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

  private

  def download(uri, limit, allowed, redirects = 3)
    raise Unavailable unless uri.is_a?(URI::HTTP) && uri.host.present? && !uri.userinfo && uri.port == uri.default_port

    address = Addrinfo.getaddrinfo(uri.hostname, uri.port, :INET, :STREAM).first&.ip_address
    raise Unavailable unless address && BLOCKED.none? { |range| range.include?(address) }

    http = Net::HTTP.new(uri.hostname, uri.port, nil)
    http.ipaddr = address
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = http.read_timeout = 3
    http.max_retries = 0
    location = nil
    http.request(Net::HTTP::Get.new(uri.request_uri, "Accept-Encoding" => "identity")) do |response|
      if response.is_a?(Net::HTTPRedirection)
        location = response["location"].presence
        raise Unavailable unless location && redirects.positive?

        break
      end
      raise Unavailable unless response.is_a?(Net::HTTPSuccess) && allowed.include?(response.content_type)
      raise Unavailable if response["content-length"].to_i > limit

      bytes = +"".b
      response.read_body do |chunk|
        raise Unavailable if bytes.bytesize + chunk.bytesize > limit

        bytes << chunk
      end
      return [uri, bytes]
    end
    download(URI.join(uri.to_s, location), limit, allowed, redirects - 1)
  end
end
