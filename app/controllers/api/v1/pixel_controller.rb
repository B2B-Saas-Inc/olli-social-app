# frozen_string_literal: true
module Api
  module V1
    class PixelController < ApplicationController
      skip_before_action :authenticate_user!

      # 1x1 transparent GIF bytes
      TRANSPARENT_GIF = [
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00,
        0x01, 0x00, 0x80, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
        0x00, 0x00, 0x00, 0x21, 0xF9, 0x04, 0x01, 0x00,
        0x00, 0x00, 0x00, 0x2C, 0x00, 0x00, 0x00, 0x00,
        0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x02, 0x44,
        0x01, 0x00, 0x3B
      ].pack("C*").freeze

      # GET /api/v1/pixel/:pixel_id/track.gif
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

        render json: { status: "ok" }, status: :ok
      end

      private

      def identify_params
        params.permit(:visitor_id, :email, :company, :linkedin_url)
      end

      def anonymize_ip(ip)
        return ip if ip.blank?

        addr = IPAddr.new(ip)
        if addr.ipv4?
          # Zero out last octet
          parts = ip.split(".")
          parts[3] = "0"
          parts.join(".")
        elsif addr.ipv6?
          # Zero out last 80 bits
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
