# frozen_string_literal: true

require "net/http"
require "timeout"

module BioPages
  # Sends one sign-up to the address the page's owner chose. The address is
  # public input, so it is held to the same rules as any fetch the app makes for a
  # stranger: https on the standard port, no credentials, a public address that is
  # checked and then pinned for the request, no redirects, short timeouts. The
  # body is signed so the receiver can tell it came from Olli:
  # X-Olli-Signature: sha256=HMAC(secret, "<timestamp>.<body>").
  class WebhookDelivery
    class Failed < StandardError; end

    TIMEOUT = 5
    MAX_URL = 2_048
    USER_AGENT = "OlliSocial-Webhooks/1"

    # Why an address can't be used, or nil. Looks the host up, so call it when
    # the owner saves, not on every page view.
    def self.refusal(url)
      return "The webhook address is too long." if url.length > MAX_URL

      uri = URI.parse(url)
      return "The webhook address must start with https://." unless uri.is_a?(URI::HTTPS) && uri.host.present?
      return "The webhook address can't contain a username or password." if uri.userinfo
      return "The webhook address must use the standard https port." unless uri.port == 443

      address = public_address(uri.hostname)
      address ? nil : "The webhook address must be a public website, not a private or local one."
    rescue URI::InvalidURIError
      "That doesn't look like a web address."
    rescue SocketError
      "We couldn't find that address. Check the spelling."
    end

    # The first IPv4 address of the host when it is a public one, else nil.
    def self.public_address(host)
      address = Addrinfo.getaddrinfo(host, 443, :INET, :STREAM).first&.ip_address
      address if address && PublicWebFetch::BLOCKED.none? { |range| range.include?(address) }
    end

    def initialize(url, secret)
      @url = url
      @secret = secret
    end

    # Returns the status code of a 2xx answer; raises Failed with a reason
    # the owner can read otherwise.
    def call(event:, id:, data:, page:)
      uri = URI.parse(@url)
      address = self.class.public_address(uri.hostname)
      raise Failed, "The address is not a public website." unless address

      body = JSON.generate({ event: event, id: id, created_at: Time.current.iso8601, page: page, data: data })
      post(uri, address, body)
    rescue URI::InvalidURIError, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::HTTPBadResponse => e
      raise Failed, "Couldn't reach the address (#{e.class.name.demodulize})."
    end

    private

    def post(uri, address, body)
      timestamp = Time.current.to_i.to_s
      http = Net::HTTP.new(uri.hostname, uri.port, nil)
      http.ipaddr = address
      http.use_ssl = true
      http.open_timeout = http.read_timeout = http.write_timeout = TIMEOUT
      http.max_retries = 0
      request = Net::HTTP::Post.new(uri.request_uri, headers(timestamp, body))
      request.body = body
      code = nil
      http.request(request) { |response| code = response.code.to_i }
      raise Failed, "The address answered #{code}." unless (200..299).cover?(code)

      code
    end

    def headers(timestamp, body)
      signature = OpenSSL::HMAC.hexdigest("SHA256", @secret, "#{timestamp}.#{body}")
      { "Content-Type" => "application/json", "User-Agent" => USER_AGENT, "X-Olli-Timestamp" => timestamp,
        "X-Olli-Signature" => "sha256=#{signature}" }
    end
  end
end
