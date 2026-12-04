# frozen_string_literal: true

# Controller: ExtensionTokensController
# Manages Chrome extension tokens for the current user.
# Authorized via workspace membership: a token only ever acts for its own user.
# The token is returned once, by create.
module Api
  module V1
    class ExtensionTokensController < BaseController
      # Skip policy_scope - singleton resource
      skip_after_action :verify_policy_scoped

      # GET /api/v1/workspaces/:workspace_id/extension_token
      # Returns the active extension token or nil.
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        token = current_user.extension_tokens
                            .where(workspace: current_workspace)
                            .active
                            .order(created_at: :desc)
                            .first

        if token
          render json: { data: serialize_token(token) }
        else
          render json: { data: nil, meta: { message: "No active token. POST to generate one." } }
        end
      end

      # POST /api/v1/workspaces/:workspace_id/extension_token
      # Generates a fresh extension token (revokes any existing).
      # Returns the raw plaintext token ONCE -- it cannot be retrieved again.
      def create
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        current_user.extension_tokens
                    .where(workspace: current_workspace)
                    .active
                    .update_all(expires_at: Time.current)

        token = current_user.extension_tokens.create!(
          workspace: current_workspace,
          expires_at: 90.days.from_now,
          metadata: { extension_version: params[:extension_version] }
        )

        # The only response that carries the token: just its digest is stored.
        data = serialize_token(token)
        data[:attributes][:token] = token.raw_token

        render json: {
          data: data,
          meta: { raw_token: token.raw_token, warning: "Copy this token now. It is not shown again." }
        }, status: :created
      end

      # DELETE /api/v1/workspaces/:workspace_id/extension_token
      # Revokes all active tokens for the user in this workspace.
      def destroy
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        count = current_user.extension_tokens
                            .where(workspace: current_workspace)
                            .active
                            .update_all(expires_at: Time.current)

        render json: { message: "#{count} token(s) revoked." }
      end

      private

      def serialize_token(token)
        {
          id: token.id,
          type: "extension_token",
          attributes: {
            active: token.active?,
            expires_at: token.expires_at,
            last_used_at: token.last_used_at,
            created_at: token.created_at,
            extension_version: token.metadata["extension_version"]
          }
        }
      end
    end
  end
end
