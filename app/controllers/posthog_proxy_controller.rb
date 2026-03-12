# frozen_string_literal: true

class PosthogProxyController < ActionController::API
  POSTHOG_HOST = ENV.fetch("POSTHOG_HOST", "https://app.posthog.com").freeze

  ALLOWED_PATHS = %w[
    capture batch decide e flags s ses
  ].freeze

  def proxy
    path = params[:path] || ""

    # Only proxy known PostHog endpoints for security
    root_path = path.split("/").first
    unless ALLOWED_PATHS.include?(root_path) || path.start_with?("static/")
      return render plain: "Not Found", status: :not_found
    end

    query = request.query_string.present? ? "?#{request.query_string}" : ""
    target_url = "#{POSTHOG_HOST}/#{path}#{query}"

    conn = Faraday.new do |f|
      f.adapter Faraday.default_adapter
      f.options.timeout = 15
      f.options.open_timeout = 5
    end

    upstream_response = conn.send(request.method.downcase.to_sym) do |req|
      req.url target_url

      # Forward relevant headers
      req.headers["Content-Type"] = request.content_type if request.content_type.present?
      req.headers["User-Agent"] = request.user_agent if request.user_agent.present?
      req.headers["X-Forwarded-For"] = request.remote_ip

      # Forward request body for POST requests
      if request.post? || request.put? || request.patch?
        req.body = request.body.read
      end
    end

    # Return the upstream response
    response_headers = {}
    %w[content-type cache-control].each do |header|
      response_headers[header] = upstream_response.headers[header] if upstream_response.headers[header]
    end

    render plain: upstream_response.body,
           status: upstream_response.status,
           content_type: upstream_response.headers["content-type"] || "application/json"
  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogProxy] Upstream request failed: #{e.message}")
    render plain: "Bad Gateway", status: :bad_gateway
  end
end
