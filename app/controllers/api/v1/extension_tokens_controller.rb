# frozen_string_literal: true

# Controller: ExtensionTokensController
# Manages Chrome extension tokens for the current user.
# Authorized via workspace membership.
module Api
  module V1
    class ExtensionTokensController < BaseController
      before_action :require_workspace_admin!, only: [:create, :destroy]

      # Skip policy_scope - singleton resource
      skip_after_action :verify_policy_scoped

      # GET /api/v1/workspaces/:workspace_id/extension_token
      # Returns the active extension token or nil.
      # GET /api/v1/workspaces/:workspace_id/extension_token
      # Returns existing active token or generates a new one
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
      # Generates a fresh extension token (revokes existing ones).
      # Generates a fresh extension token (revokes any existing).
      # Returns the raw plaintext token ONCE -- it cannot be retrieved again.
      # Generates a fresh extension token (revokes any existing)
      def create
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        # Revoke any existing active tokens for this user+workspace
        current_user.extension_tokens
          .where(workspace: current_workspace)
          .active
          .update_all(expires_at: Time.current)

        token = current_user.extension_tokens.create!(
          workspace: current_workspace,
          expires_at: 90.days.from_now,
          metadata: { extension_version: params[:extension_version] }
        )

        render json: {
          data: serialize_token(token),
          meta: { raw_token: token.raw_token, warning: "Store this token securely." }
        # Create a new token -- the raw_token virtual attribute is set during creation
        token = ExtensionToken.create!(
          user: current_user,
          workspace: current_workspace
        )

        render json: { data: serialize_token(token) }, status: :created
      end

      # DELETE /api/v1/workspaces/:workspace_id/extension_token
      # Revokes all active extension tokens.
      # Revokes all active tokens for the user in this workspace.
      # Revokes all active tokens for the user
      def destroy
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        count = current_user.extension_tokens
        current_user.extension_tokens
          .where(workspace: current_workspace)
          .active
          .update_all(expires_at: Time.current)

        render json: { message: "#{count} token(s) revoked." }
        render json: { data: nil, meta: { message: "Extension token revoked" } }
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
            created_at: token.created_at
          }
          token: token.token,
          created_at: token.created_at,
          expires_at: token.expires_at,
          last_used_at: token.last_used_at,
          extension_version: token.metadata["extension_version"]
        }
      end
    end
  end
end
