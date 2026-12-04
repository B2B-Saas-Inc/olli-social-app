# frozen_string_literal: true

module Api
  module V1
    # One OAuth grant and the accounts that came with it. Managed by the person
    # who connected it, or a workspace admin.
    class SocialConnectionsController < BaseController
      before_action :set_connection

      # DELETE /api/v1/workspaces/:workspace_id/social_connections/:id
      def destroy
        @connection.disconnect!
        render json: { data: { disconnected: true } }
      end

      # POST /api/v1/workspaces/:workspace_id/social_connections/:id/refresh
      # Re-reads the company pages a LinkedIn member administers.
      def refresh
        refreshable = @connection.platform == "linkedin" && @connection.status_active?
        return render_error("Reconnect this account to refresh it.") unless refreshable

        accounts = ::Social::AccountSync.new(@connection).linkedin
        render json: { data: { accounts: accounts.size } }
      rescue Faraday::Error, ::CircuitBreaker::CircuitOpenError => e
        Rails.logger.warn("[SocialConnections] LinkedIn refresh failed: #{e.class}")
        render_error("LinkedIn did not answer. Try again in a few minutes.", status: :bad_gateway)
      end

      private

      def set_connection
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        # One waiting to be reconnected can still be disconnected.
        @connection = current_workspace.integrations
                                       .where(status: %i[active error], platform: ::SocialAccount::PLATFORMS)
                                       .find(params[:id])
        return if @connection.user_id == current_user.id || current_membership&.role_admin?

        forbidden
      end
    end
  end
end
