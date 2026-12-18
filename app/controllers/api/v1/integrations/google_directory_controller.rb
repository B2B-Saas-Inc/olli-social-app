# frozen_string_literal: true

module Api
  module V1
    module Integrations
      # A one-off Google sign-in that reads the admin's Google Workspace
      # directory for a member import. Unlike other integrations it saves no
      # connection: the list read is held for the admin's browser, which the
      # callback sends back to Settings, Team.
      class GoogleDirectoryController < BaseController
        skip_before_action :authenticate_user!, only: :callback
        before_action :require_workspace_admin!, only: :authorize

        # GET /v1/workspaces/:workspace_id/member_import/google/authorize
        def authorize
          unless MemberImport::GoogleDirectory.configured?
            return render_error("Google Workspace import is not set up on this server yet.",
                                code: "platform_not_configured", status: :unprocessable_content)
          end

          state = encode_oauth_state(user_id: current_user.id, workspace_id: current_workspace.id,
                                     purpose: "member_import")
          render json: { data: { authorize_url: MemberImport::GoogleDirectory.authorize_url(state) } }
        end

        # GET /v1/integrations/google_directory/callback
        def callback
          state = decode_oauth_state(params[:state])
          return redirect_to_team(nil, error: "That sign-in link expired. Import from Google again.") unless valid?(state)

          user = User.find(state[:user_id])
          workspace = user.workspaces.find(state[:workspace_id])
          return redirect_to_team(workspace, error: "Only workspace admins can import members.") unless admin?(user, workspace)
          return redirect_to_team(workspace, error: "The Google sign-in was cancelled.") if params[:error].present?

          result = MemberImport::GoogleDirectory.new(params.require(:code)).call
          redirect_to_team(workspace, import_id: MemberImport::Store.write(result, user: user, workspace: workspace))
        rescue MemberImport::Directory::Error => e
          redirect_to_team(workspace, error: e.message)
        rescue ActiveRecord::RecordNotFound, ActionController::ParameterMissing
          redirect_to_team(nil, error: "That sign-in link expired. Import from Google again.")
        end

        private

        def valid?(state)
          state.present? && state[:purpose] == "member_import"
        end

        # Checked again: admin rights or the account can change while the
        # admin is at Google.
        def admin?(user, workspace)
          return false if user.disabled_at.present?

          user.superadmin? || workspace.workspace_memberships.active_members.exists?(user: user, role: :admin)
        end

        def redirect_to_team(workspace, import_id: nil, error: nil)
          path = workspace ? "/app/#{workspace.slug}/settings" : "/settings"
          query = { tab: "team", import: "google" }
          query[:import_id] = import_id if import_id
          query[:import_error] = error.truncate(200) if error

          redirect_to "#{ENV.fetch("FRONTEND_URL")}#{path}?#{query.to_query}", allow_other_host: true
        end
      end
    end
  end
end
