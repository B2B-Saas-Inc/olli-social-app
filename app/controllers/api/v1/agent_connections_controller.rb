# frozen_string_literal: true

module Api
  module V1
    # The agent apps the current user has connected through OAuth, one per
    # consent, and the way to disconnect one.
    class AgentConnectionsController < BaseController
      before_action :require_web_session!
      skip_after_action :verify_authorized
      skip_after_action :verify_policy_scoped

      # GET /v1/profile/agent_connections
      def index
        latest = current_user.agent_oauth_tokens.live.includes(:agent_oauth_client)
                             .order(created_at: :desc).group_by(&:grant_id).values
        # Refreshing replaces the token, so the connection is as old as its first one.
        connected = current_user.agent_oauth_tokens.where(grant_id: latest.map { |tokens| tokens.first.grant_id })
                                .group(:grant_id).minimum(:created_at)
        render json: {
          data: latest.map do |tokens|
            {
              id: tokens.first.grant_id, type: "agent_connection",
              attributes: {
                client_name: tokens.first.agent_oauth_client.name,
                connected_at: connected[tokens.first.grant_id],
                last_used_at: tokens.filter_map(&:last_used_at).max
              }
            }
          end
        }
      end

      # DELETE /v1/profile/agent_connections/:id
      def destroy
        tokens = current_user.agent_oauth_tokens.where(grant_id: params[:id])
        raise ActiveRecord::RecordNotFound if tokens.none?

        AgentOAuth.revoke_grant(params[:id])
        head :no_content
      end

      private

      def require_web_session!
        forbidden if api_key_request? || impersonator_id
      end
    end
  end
end
