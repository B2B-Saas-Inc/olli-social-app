# frozen_string_literal: true

# Removes data that must not leave the app from PostHog logs and events: query
# strings (confirmation tokens, avatar messages), request parameters, email
# addresses and credentials. Also drops health-check and proxy noise.
module PosthogScrubber
  EMAIL = /[\w.+-]+@[\w-]+(\.[\w-]+)+/
  CREDENTIAL = %r{(Bearer\s+)[\w.~+/-]+=*|\b(?:olli_sk|sk|phx|phs)[-_][\w-]{8,}}
  QUERY_STRING = %r{((?:https?://|/)[^\s"'?]*)\?[^\s"']*}
  NOISY_PATH = %r{\A(/up\z|/health|/ingest/)}
  # Rails logs this line before the request context that carries url.path exists.
  NOISY_START = %r{\AStarted \w+ "(/up"|/health|/ingest/)}
  URL_KEYS = ["url.full", "$current_url"].freeze
  # Rails' "Started GET ... for <address> at ..." line names the visitor.
  CLIENT_ADDRESS = /\A(\s*Started .*) for [\h.:]+ at /
  # Pixel requests come from visitors to customers' sites.
  VISITOR_PATH = %r{/v1/pixel/}

  module_function

  def text(value)
    value.to_s
         .sub(CLIENT_ADDRESS, "\\1 at ")
         .gsub(QUERY_STRING) { "#{Regexp.last_match(1)}?[filtered]" }
         .gsub(EMAIL, "[email]")
         .gsub(CREDENTIAL) { "#{Regexp.last_match(1)}[credential]" }
  end

  # @return [Hash, nil] the record to send, or nil to drop it
  def log_record(record)
    attributes = record[:attributes] || {}
    body = record[:body].to_s
    return nil if noise?(body, attributes)

    attributes = attributes.except("rails.params", "rails.job.arguments")
    attributes = attributes.to_h { |key, value| [key, value.is_a?(String) ? text(value) : value] }
    record.merge(body: text(body), attributes: attributes)
  end

  def event(event)
    properties = event[:properties]
    return event unless properties.is_a?(Hash)

    properties.each_key do |key|
      next unless URL_KEYS.include?(key.to_s) && properties[key].is_a?(String)

      properties[key] = text(properties[key])
    end
    scrub_exceptions(properties)
    properties.delete_if { |key, _| key.to_s == "$ip" } if properties["$current_url"].to_s.match?(VISITOR_PATH)
    properties[:environment] ||= Rails.env.to_s unless properties.key?("environment")
    event
  end

  # HTTP client errors quote the request URL, which can carry a token or secret.
  def scrub_exceptions(properties)
    list = properties["$exception_list"] || properties[:$exception_list]
    Array(list).each do |exception|
      key = exception.key?("value") ? "value" : :value
      exception[key] = text(exception[key]) if exception[key].is_a?(String)
    end
  end

  def noise?(body, attributes)
    path = attributes["url.path"].to_s
    return true if path.match?(NOISY_PATH) || body.match?(NOISY_START)
    # Request parameters hold prompts, post drafts and personal data.
    return true if body.lstrip.start_with?("Parameters:")
    return true if attributes["rails.controller"].to_s.match?(/HealthController|PosthogProxyController/)

    attributes["rails.job.class"] == "PosthogEventJob" || body.include?("PosthogEventJob")
  end
end
