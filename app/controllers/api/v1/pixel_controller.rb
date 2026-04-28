# frozen_string_literal: true

module Api
  module V1
    # PixelController handles cross-origin tracking pixel requests.
    #
    # Endpoints:
    #   GET  /v1/pixel/:pixel_id/track.gif  -- Record a page view (returns 1x1 GIF)
    #   POST /v1/pixel/:pixel_id/identify   -- Associate visitor with PII (email, company)
    #
    # CORS is restricted to an explicit origin allowlist defined in
    # config/initializers/cors.rb (PIXEL_ALLOWED_ORIGINS env var).
    # Responses from these endpoints never echo back PII to prevent
    # exfiltration via cross-origin calls. See MEDIUM-1.
    class PixelController < ApplicationController
      skip_before_action :authenticate_user!
      before_action :validate_pixel_origin

      # 1x1 transparent GIF bytes (pre-computed, frozen for performance).
      TRANSPARENT_GIF = [
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00,
        0x01, 0x00, 0x80, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
        0x00, 0x00, 0x00, 0x21, 0xF9, 0x04, 0x01, 0x00,
        0x00, 0x00, 0x00, 0x2C, 0x00, 0x00, 0x00, 0x00,
        0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x02, 0x44,
        0x01, 0x00, 0x3B
      ].pack("C*").freeze

      # GET /api/v1/pixel/:pixel_id/track.gif
      #
      # Records a page view asynchronously and returns a 1x1 transparent GIF.
      # The IP address is anonymised before being enqueued.
      def track
        RecordPageViewJob.perform_later(
          pixel_id: params[:pixel_id],
          visitor_id: params[:visitor_id].presence || SecureRandom.uuid,
          url: params[:url].to_s,
          referrer: params[:referrer].to_s,
          user_agent: request.user_agent.to_s,
          ip: anonymize_ip(request.remote_ip)
        )

        # Return 1x1 transparent GIF with no-cache headers
        response.headers["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
        response.headers["Pragma"] = "no-cache"
        response.headers["Expires"] = "0"

        send_data TRANSPARENT_GIF, type: "image/gif", disposition: "inline"
      end

      # POST /api/v1/pixel/:pixel_id/identify
      #
      # Associates a visitor_id with PII fields (email, company, linkedin_url).
      # The response intentionally contains NO PII -- only a status confirmation
      # -- so that a cross-origin caller cannot read back sensitive data.
      def identify
        pixel = PixelConfig.active.find_by(pixel_id: params[:pixel_id])
        unless pixel
          render json: { error: { code: "not_found", message: "Pixel not found" } }, status: :not_found
          return
        end

        visitor_id = identify_params[:visitor_id]
        unless visitor_id.present?
          render json: { error: { code: "bad_request", message: "visitor_id is required" } }, status: :bad_request
          return
        end

        session = VisitorSession.find_or_initialize_by(
          workspace: pixel.workspace,
          visitor_id: visitor_id
        )

        session.email = identify_params[:email] if identify_params[:email].present?
        session.company = identify_params[:company] if identify_params[:company].present?
        session.linkedin_url = identify_params[:linkedin_url] if identify_params[:linkedin_url].present?
        session.first_seen_at ||= Time.current
        session.last_seen_at = Time.current
        session.save!

        # Return minimal, PII-free response. Do NOT echo email, company, or
        # any visitor fields back to the caller.
        render json: { status: "ok" }, status: :ok
      end

      private

      # Permitted parameters for the identify endpoint.
      def identify_params
        params.permit(:visitor_id, :email, :company, :linkedin_url)
      end

      # Validates that the request Origin header matches the configured
      # pixel origin allowlist. Requests without an Origin header (e.g.
      # direct image loads for the tracking GIF) are allowed through since
      # browsers omit Origin on simple GET requests for images.
      def validate_pixel_origin
        origin = request.headers["Origin"]
        return if origin.blank? # Simple requests (img src) have no Origin

        allowed = pixel_allowed_origins
        unless allowed.any? { |allowed_origin| origin == allowed_origin }
          Rails.logger.warn("[PixelController] Rejected request from disallowed origin: #{origin}")
          render json: { error: { code: "forbidden", message: "Origin not allowed" } }, status: :forbidden
        end
      end

      # Returns the list of origins permitted to call pixel endpoints.
      # Loaded from PIXEL_ALLOWED_ORIGINS env var (comma-separated), with
      # FRONTEND_URL always included as a default.
      def pixel_allowed_origins
        @pixel_allowed_origins ||= begin
          origins = ENV.fetch("PIXEL_ALLOWED_ORIGINS", "").split(",").map(&:strip).reject(&:blank?)
          frontend = ENV.fetch("FRONTEND_URL", "http://localhost:3001")
          origins << frontend unless origins.include?(frontend)
          origins
        end
      end

      # Anonymises an IP address by zeroing out the host portion.
      # IPv4: last octet set to 0. IPv6: last 80 bits set to 0.
      def anonymize_ip(ip)
        return ip if ip.blank?

        addr = IPAddr.new(ip)
        if addr.ipv4?
          parts = ip.split(".")
          parts[3] = "0"
          parts.join(".")
        elsif addr.ipv6?
          parts = addr.to_string.split(":")
          parts[5..7] = ["0000", "0000", "0000"]
          parts.join(":")
        else
          ip
        end
      rescue IPAddr::InvalidAddressError
        ip
      end
    end
  end
end
