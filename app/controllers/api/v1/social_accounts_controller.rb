# frozen_string_literal: true

module Api
  module V1
    # The personal profiles and company pages a member can publish to.
    class SocialAccountsController < BaseController
      skip_after_action :verify_policy_scoped, only: :index
      before_action :require_workspace_admin!, only: :company_page

      # GET /api/v1/workspaces/:workspace_id/social_accounts
      # Lists where a new post can go. include_all=true adds the company pages
      # this workspace does not publish as, for Settings.
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        ::Social::AccountSync.backfill_linkedin(current_workspace)

        scope = include_all? ? :available_to : :destinations_for
        accounts = ::SocialAccount.public_send(scope, current_user, current_workspace)
                                  .includes(:integration, :user, :workspace)
                                  .order(:platform, :account_type, :name)

        render json: {
          data: accounts.map { |account| serialize(account) },
          meta: { configured: ::Social::Providers.status, company_pages_needed: company_pages.undecided,
                  slack_amplification: slack_amplification,
                  # Compose shows each network's limit as the text changes (spec 5.3).
                  text_limits: ::Social::PostRules::TEXT_LIMITS }
        }
      end

      # PUT /api/v1/workspaces/:workspace_id/social_accounts/company_page
      # platform, and social_account_id: the page to publish as, or blank for
      # no company page on that network.
      def company_page
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        platform = params[:platform].to_s
        return render_error("Unknown platform.") unless ::SocialAccount::PLATFORMS.include?(platform)

        page = params[:social_account_id].presence &&
               current_workspace.social_accounts.status_active
                                .where(platform: platform, account_type: "organization")
                                .find(params[:social_account_id])
        company_pages.choose!(platform, page)

        render json: { data: { platform: platform, social_account_id: page&.id } }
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

      def slack_amplification
        return unless current_workspace.integrations.exists?(platform: "slack", status: :active)
        return unless SlackAmplification.permitted?(current_workspace, current_user)

        { default_message: SlackAmplification::DEFAULT_MESSAGE }
      end

      def include_all?
        ActiveModel::Type::Boolean.new.cast(params[:include_all])
      end

      def company_pages
        @company_pages ||= ::Social::CompanyPages.new(current_workspace)
      end

      def serialize(account)
        {
          id: account.id,
          integration_id: account.integration_id,
          platform: account.platform,
          account_type: account.account_type,
          external_id: account.external_id,
          youtube_visibilities: account.platform == "youtube" ? ::Youtube::OAuthService.visibilities : nil,
          destination: company_pages.destination?(account),
          name: account.name,
          handle: account.handle,
          avatar_url: account.picture_url,
          owner: { id: account.user_id, name: account.user.display_name.presence || account.user.email },
          engagement_actions: ::ScheduledEngagement.actions_for(account),
          mine: account.user_id == current_user.id,
          needs_reconnect: !account.integration.status_active? ||
            (account.integration.refresh_token.blank? && account.integration.token_expired?)
        }
      end
    end
  end
end
