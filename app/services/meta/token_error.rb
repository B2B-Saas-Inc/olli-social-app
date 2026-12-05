# frozen_string_literal: true

module Meta
  # Facebook and Instagram answer a token they no longer accept, whether it
  # expired or was revoked, with error code 190.
  module TokenError
    INVALID_TOKEN_CODE = 190

    def self.invalid_token?(error)
      return false unless error.is_a?(Faraday::Error)

      body = JSON.parse(error.response_body.to_s)
      body.is_a?(Hash) && body["error"].is_a?(Hash) && body.dig("error", "code") == INVALID_TOKEN_CODE
    rescue JSON::ParserError
      false
    end
  end
end
