# frozen_string_literal: true

class PosthogProxyController < ActionController::API
  POSTHOG_HOST = ENV.fetch("POSTHOG_HOST", "https://us.i.posthog.com").freeze

  # Skip parameter parsing — we need the raw body untouched
  skip_before_action :verify_authenticity_token, raise: false

  def proxy
    path = params[:path] || ""
    query = request.query_string.present? ? "?#{request.query_string}" : ""
    target_url = "#{POSTHOG_HOST}/#{path}#{query}"

    conn = Faraday.new do |f|
      f.adapter Faraday.default_adapter
      f.options.timeout = 15
      f.options.open_timeout = 5
    end

    upstream_response = conn.send(request.method.downcase.to_sym) do |req|
      req.url target_url

      # Forward all relevant headers transparently
      req.headers["Content-Type"] = request.content_type if request.content_type.present?
      req.headers["Content-Encoding"] = request.headers["Content-Encoding"] if request.headers["Content-Encoding"].present?
      req.headers["Accept"] = request.headers["Accept"] if request.headers["Accept"].present?
      req.headers["Accept-Encoding"] = request.headers["Accept-Encoding"] if request.headers["Accept-Encoding"].present?
      req.headers["User-Agent"] = request.user_agent if request.user_agent.present?
      req.headers["X-Forwarded-For"] = request.remote_ip
      req.headers["Origin"] = request.headers["Origin"] if request.headers["Origin"].present?

      # Use raw_post to get the untouched request body (request.body.read
      # returns empty after Rails middleware consumes it)
      if request.post? || request.put? || request.patch?
        req.body = request.raw_post
      end
    end

    # Pass through the response exactly as-is
    send_data upstream_response.body,
              status: upstream_response.status,
              type: upstream_response.headers["content-type"] || "application/octet-stream",
              disposition: "inline"
  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogProxy] Upstream request failed: #{e.message}")
    head :bad_gateway
  end
end
