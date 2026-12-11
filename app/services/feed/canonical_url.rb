# frozen_string_literal: true

module Feed
  # The form of an address used to spot the same link twice (spec 6.4): scheme
  # and host in lower case, no fragment, default port or trailing slash, and
  # without the tracking parameters that differ between two shares of one page.
  module CanonicalUrl
    TRACKING = /\A(utm_\w+|fbclid|gclid|dclid|msclkid|mc_cid|mc_eid|igshid|ref_src|_hsenc|_hsmi|mkt_tok|trk|trackingId|li_fat_id)\z/i

    def self.call(url)
      uri = URI.parse(url.to_s.strip)
      return url.to_s.strip unless uri.is_a?(URI::HTTP) && uri.host

      query = URI.decode_www_form(uri.query.to_s).reject { |key, _| key.match?(TRACKING) }.sort
      path = uri.path.to_s.sub(%r{/+\z}, "")
      port = uri.port == uri.default_port ? "" : ":#{uri.port}"
      out = "#{uri.scheme.downcase}://#{uri.host.downcase.delete_prefix("www.")}#{port}#{path}"
      out += "?#{URI.encode_www_form(query)}" if query.any?
      out
    rescue URI::Error, ArgumentError
      url.to_s.strip
    end
  end
end
