# frozen_string_literal: true

module BioPages
  # Counts visitors without a cookie. The IP address, user agent and scope are
  # hashed with a salt that changes every UTC day and is forgotten after 25
  # hours, so a visitor can be followed through one day and not between days.
  module VisitorHash
    SALT_TTL = 25.hours

    # nil when the browser asks not to be tracked (Sec-GPC or DNT).
    def self.for(request, scope:)
      return if opted_out?(request)

      ip = Rack::Attack.client_ip(request).to_s
      return if ip.empty?

      OpenSSL::HMAC.hexdigest("SHA256", salt, [ip, request.user_agent.to_s, scope].join("|")).first(16)
    end

    def self.opted_out?(request)
      request.get_header("HTTP_SEC_GPC") == "1" || request.get_header("HTTP_DNT") == "1"
    end

    def self.salt
      day = Time.now.utc.to_date.iso8601
      Rails.cache.fetch("bio_pages:visitor_salt:#{day}", expires_in: SALT_TTL) { SecureRandom.hex(32) }
    end
  end
end
