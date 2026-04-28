# frozen_string_literal: true

module Api
  module V1
    # Receives analytics data pushed from the Olli Chrome extension.
    # Authentication is via extension token (not JWT) since the extension
    # operates outside the normal browser session.
    #
    # SECURITY:
    # - Extension tokens are authenticated via SHA-256 digest lookup
    #   (no plaintext tokens in the database)
    # - Rate limiting is applied per-IP and per-token via Rack::Attack
    #   to prevent brute-force token guessing
    class ExtensionController < ActionController::API
      before_action :authenticate_extension_token!

      # POST /api/v1/extension/analytics
      # Receives a batch of analytics snapshots from the extension.
      def analytics
        snapshots_data = params.require(:snapshots)

        snapshots = snapshots_data.map do |snapshot|
          @extension_token.extension_analytics_snapshots.create!(
            user: @extension_token.user,
            workspace: @extension_token.workspace,
            snapshot_type: snapshot[:type],
            data: snapshot[:data] || {},
            collected_at: snapshot[:collected_at] || Time.current,
            linkedin_page_url: snapshot[:page_url],
            extension_version: snapshot[:extension_version] || @extension_token.metadata["extension_version"]
          )
        end

        @extension_token.touch_last_used!

        render json: {
          data: { received: snapshots.size },
          meta: { processed_at: Time.current }
        }, status: :created
      rescue ActionController::ParameterMissing => e
        render_error(e.message, status: :unprocessable_entity, code: "PARAMETER_MISSING")
      rescue ActiveRecord::RecordInvalid => e
        render_error(e.message, status: :unprocessable_entity, code: "VALIDATION_ERROR")
      end

      # GET /api/v1/extension/status
      # Returns connection status for the extension popup.
      def status
        @extension_token.touch_last_used!
        render json: {
          data: {
            connected: true,
            user: {
              id: @extension_token.user.id,
              name: @extension_token.user.display_name,
              email: @extension_token.user.email
            },
            workspace: {
              id: @extension_token.workspace.id,
              name: @extension_token.workspace.name
            },
            last_sync: @extension_token.last_used_at,
            expires_at: @extension_token.expires_at
          }
        }
      end

      private

      # Authenticates the request using the extension token.
      #
      # The token can be provided via:
      # - X-Olli-Extension-Token header (preferred)
      # - extension_token query/body parameter (fallback)
      #
      # Uses ExtensionToken.authenticate which computes a SHA-256 digest
      # of the provided token and looks it up in the database. This ensures
      # no plaintext tokens are ever compared or stored.
      def authenticate_extension_token!
        token_value = request.headers["X-Olli-Extension-Token"] ||
                      params[:extension_token]

        unless token_value.present?
          return render json: { error: { code: "UNAUTHORIZED", message: "Extension token required" } }, status: :unauthorized
        end

        # Authenticate via digest lookup (constant-time via database comparison)
        @extension_token = ExtensionToken.authenticate(token_value)

        unless @extension_token
          return render json: { error: { code: "UNAUTHORIZED", message: "Invalid or expired extension token" } }, status: :unauthorized
        end
      end
    end
  end
end
