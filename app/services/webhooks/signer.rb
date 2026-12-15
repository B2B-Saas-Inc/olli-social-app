# frozen_string_literal: true

module Webhooks
  # The signature a receiver recomputes to know a call came from Olli:
  # HMAC-SHA256 of "<timestamp>.<request id>.<raw body>" keyed with the
  # endpoint's secret, hex encoded, prefixed "v1=".
  module Signer
    VERSION = "v1"

    def self.signature(secret:, timestamp:, request_id:, body:)
      digest = OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{request_id}.#{body}")
      "#{VERSION}=#{digest}"
    end
  end
end
