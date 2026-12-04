# frozen_string_literal: true

module Api
  module V1
    # The personal profiles and company pages a member can publish to.
    class SocialAccountsController < BaseController
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/social_accounts
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        backfill_linkedin_accounts

        accounts = ::SocialAccount.available_to(current_user, current_workspace)
                                  .includes(:integration, :user)
                                  .order(:platform, :account_type, :name)

        render json: {
          data: accounts.map { |account| serialize(account) },
          meta: { configured: ::Social::Providers.status }
        }
      end

      # PATCH /api/v1/workspaces/:workspace_id/social_accounts/:id
      # Only X and Instagram: elsewhere the network says what the account is.
      def update
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        account = current_workspace.social_accounts.find(params[:id])
        return forbidden unless account.user_id == current_user.id

        return render_error("This account's type is set by the network.") unless ::SocialAccount::OWNER_TYPED_PLATFORMS.include?(account.platform)

        if account.update(params.permit(:account_type))
          render json: { data: serialize(account) }
        else
          render_validation_error(account.errors)
        end
      end

      private

      # LinkedIn connections made before social accounts existed.
      def backfill_linkedin_accounts
        current_workspace.integrations.active_integrations.by_platform("linkedin")
                         .where.missing(:social_accounts)
                         .find_each { |integration| ::Social::AccountSync.new(integration).linkedin_from_settings }
      end

      def serialize(account)
        {
          id: account.id,
          integration_id: account.integration_id,
          platform: account.platform,
          account_type: account.account_type,
          name: account.name,
          handle: account.handle,
          avatar_url: account.avatar_url,
          owner: { id: account.user_id, name: account.user.display_name.presence || account.user.email },
          mine: account.user_id == current_user.id,
          needs_reconnect: !account.integration.status_active? ||
            (account.integration.refresh_token.blank? && account.integration.token_expired?)
        }
      end
    end
  end
end
