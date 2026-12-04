# frozen_string_literal: true

module Social
  # Faraday's own messages include the request URL, which for OAuth calls can
  # carry a client secret or token. Only the provider's response body is used.
  module ErrorMessage
    def self.from(error)
      case error
      when PublishError then error.message
      when Faraday::TimeoutError, Faraday::ConnectionFailed then "The network did not answer in time."
      when Faraday::Error then from_response(error.response_status, error.response_body)
      else "Unexpected error (#{error.class.name})."
      end
    end

    def self.from_response(status, body)
      detail = detail_in(body.is_a?(String) ? JSON.parse(body) : body)
      detail ? "#{detail} (HTTP #{status})" : "The network rejected the request (HTTP #{status})."
    rescue JSON::ParserError
      "The network rejected the request (HTTP #{status})."
    end

    def self.detail_in(data)
      return unless data.is_a?(Hash)

      nested = data["error"].is_a?(Hash) ? data["error"] : {}
      [nested["error_user_msg"], nested["message"], data["error_message"], data["error_description"],
       data["detail"], data["message"], data.dig("errors", 0, "message"), data["title"]]
        .find(&:present?)
    end
    private_class_method :detail_in
  end
end
