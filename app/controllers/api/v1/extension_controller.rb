# frozen_string_literal: true

module Api
  module V1
    # Receives analytics data pushed from the Olli Chrome extension.
    # Authentication is via extension token (not JWT) since the extension
    # operates outside the normal browser session.
    class ExtensionController < ActionController::API
      include ErrorResponse

      MAX_SNAPSHOTS = 200

      before_action :authenticate_extension_token!

      # POST /api/v1/extension/analytics
      # Receives a batch of analytics snapshots from the extension. A batch is
      # stored whole or not at all, so the extension can simply resend it.
      def analytics
        batch = Array(params.require(:snapshots))
        return render_error("Send at most #{MAX_SNAPSHOTS} snapshots at a time.") if batch.size > MAX_SNAPSHOTS

        ExtensionAnalyticsSnapshot.transaction do
          batch.each { |snapshot| store(snapshot) }
        end

        @extension_token.touch_last_used!

        render json: {
          data: { received: batch.size },
          meta: { processed_at: Time.current }
        }, status: :created
      rescue ActionController::ParameterMissing => e
        render_error(e.message, status: :unprocessable_entity, code: "PARAMETER_MISSING")
      rescue ActiveRecord::RecordInvalid => e
        render_error(e.message, status: :unprocessable_entity, code: "VALIDATION_ERROR")
      end

      # GET /api/v1/extension/status
      # Returns connection status for the extension popup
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

      def store(snapshot)
        snapshot = ActionController::Parameters.new unless snapshot.is_a?(ActionController::Parameters)
        data = snapshot[:data]

        @extension_token.extension_analytics_snapshots.create!(
          user: @extension_token.user,
          workspace: @extension_token.workspace,
          snapshot_type: snapshot[:type],
          # Free-form per snapshot type; stored as JSON, never mass-assigned.
          data: data.respond_to?(:to_unsafe_h) ? data.to_unsafe_h : {},
          collected_at: snapshot[:collected_at] || Time.current,
          linkedin_page_url: snapshot[:page_url],
          extension_version: snapshot[:extension_version] || @extension_token.metadata["extension_version"]
        )
      end

      # A token stops working when its owner is disabled or leaves the workspace.
      def token_owner_active?(token)
        token.user.disabled_at.blank? &&
          token.user.workspace_memberships.exists?(workspace_id: token.workspace_id, status: :active)
      end

      def authenticate_extension_token!
        token_value = request.headers["X-Olli-Extension-Token"] ||
                      params[:extension_token]

        unless token_value.present?
          return render json: { error: { code: "UNAUTHORIZED", message: "Extension token required" } }, status: :unauthorized
        end

        @extension_token = ExtensionToken.active.find_by(token: token_value)

        return if @extension_token && token_owner_active?(@extension_token)

        render json: { error: { code: "UNAUTHORIZED", message: "Invalid or expired extension token" } }, status: :unauthorized
      end
    end
  end
end
