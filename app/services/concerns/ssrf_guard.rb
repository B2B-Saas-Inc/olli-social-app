# frozen_string_literal: true

# Shared SSRF guard for services that make outbound HTTP requests.
# Raises SsrfGuard::UnsafeUrlError for URLs that resolve to private/loopback addresses.
module SsrfGuard
  BLOCKED_CIDRS = [
    IPAddr.new("127.0.0.0/8"),
    IPAddr.new("10.0.0.0/8"),
    IPAddr.new("172.16.0.0/12"),
    IPAddr.new("192.168.0.0/16"),
    IPAddr.new("169.254.0.0/16"),
    IPAddr.new("::1/128"),
    IPAddr.new("fc00::/7"),
    IPAddr.new("fe80::/10")
  ].freeze

  class UnsafeUrlError < StandardError; end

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
end
