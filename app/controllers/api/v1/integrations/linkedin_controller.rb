# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class LinkedinController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_configured_provider, only: [:authorize]
        before_action :require_integration, only: %i[disconnect sync organizations select_organization analytics mentions]
        before_action :require_workspace_admin!, only: [:select_organization]

        # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/authorize
        def authorize
          oauth = ::Linkedin::OAuthService.new
          url = oauth.authorization_url(state: oauth_state)

          render json: {
            data: { authorize_url: url },
            meta: {}
          }, status: :ok
        end

        # GET /api/v1/integrations/linkedin/callback
        def callback
          complete_oauth do |_state, user, workspace|
            token_data = ::Linkedin::OAuthService.new.exchange_code(params[:code])
            profile = ::Linkedin::ProfileService.new(token_data[:access_token]).fetch_profile

            integration = workspace.integrations.find_or_initialize_by(platform: "linkedin", user: user)
            integration.assign_attributes(
              access_token: token_data[:access_token],
              refresh_token: token_data[:refresh_token],
              token_expires_at: token_data[:expires_at],
              scopes: token_data[:scope].to_s.split(/[\s,]+/),
              status: :active,
              connected_at: Time.current,
              platform_settings: (integration.platform_settings || {}).merge(
                "linkedin_user_id" => profile[:id],
                "display_name" => profile[:display_name],
                "email" => profile[:email],
                "profile_picture_url" => profile[:profile_picture_url]
              )
            )
            integration.save!

            sync_linkedin_accounts(integration)
          end
        end

        # DELETE /api/v1/workspaces/:workspace_id/integrations/linkedin/disconnect
        def disconnect
          current_integration.disconnect!

          render json: {
            data: { disconnected: true },
            meta: {}
          }, status: :ok
        end

        # POST /api/v1/workspaces/:workspace_id/integrations/linkedin/sync
        def sync
          # perform_later — sync takes 60+ seconds (100+ posts × 0.5s sleep + API calls).
          # perform_now blocks the Puma worker and causes browser timeout.
          LinkedinSyncJob.perform_later(current_workspace.id)

          render json: {
            data: { synced: true },
            meta: { message: "LinkedIn sync queued" }
          }, status: :ok
        end

        # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/organizations
        def organizations
          service = ::Linkedin::OrganizationService.new(current_integration)

          orgs = service.fetch_organizations

          render json: {
            data: orgs,
            meta: { count: orgs.size }
          }, status: :ok
        end

        # PATCH /api/v1/workspaces/:workspace_id/integrations/linkedin/select_organization
        def select_organization
          settings = (current_integration.platform_settings || {}).merge(
            "selected_organization_id" => params[:organization_id],
            "selected_organization_name" => params[:organization_name],
            "selected_organization_logo_url" => params[:organization_logo_url]
          )

          current_integration.update!(platform_settings: settings)
          ::Social::AccountSync.new(current_integration).linkedin_from_settings
          publish_as_selected_page

          render json: {
            data: { updated: true, organization_id: params[:organization_id] },
            meta: {}
          }, status: :ok
        end

        # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/analytics
        # Lifetime share statistics for the company page named by
        # organization_id, or else the one selected for the workspace.
        def analytics
          integration, organization_id = analytics_source
          analytics_data = ::Linkedin::PostService.new(integration).fetch_analytics(organization_id: organization_id)

          render json: {
            data: analytics_data,
            meta: {}
          }, status: :ok
        end

        # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/mentions
        def mentions
          service = ::Linkedin::MentionsService.new(current_integration)

          mentions_data = service.fetch_mentions(
            organization_id: params[:organization_id],
            count: params.fetch(:count, 20).to_i
          )

          render json: {
            data: mentions_data,
            meta: {}
          }, status: :ok
        end

        private

        # The page picked here is also the workspace's company page for posts.
        def publish_as_selected_page
          page = current_integration.social_accounts.status_active
                                    .find_by(account_type: "organization", external_id: params[:organization_id].to_s)
          ::Social::CompanyPages.new(current_workspace).choose!("linkedin", page) if page
        end

        # A selected page is read through the connection that selected it, as
        # LinkedinSyncJob does.
        def analytics_source
          return [current_integration, params[:organization_id]] if params[:organization_id].present?

          primary = current_workspace.integrations.primary_linkedin
          [primary, primary.platform_settings["selected_organization_id"].presence]
        end

        # The profile is saved even when LinkedIn will not list company pages;
        # "Refresh company pages" picks them up later.
        def sync_linkedin_accounts(integration)
          ::Social::AccountSync.new(integration).linkedin
        rescue Faraday::Error, ::CircuitBreaker::CircuitOpenError => e
          Rails.logger.warn("[OAuth] LinkedIn company pages not listed: #{e.class}")
        end

        # A connection waiting to be reconnected can still be removed.
        def integration_statuses
          action_name == "disconnect" ? %i[active error] : super
        end

        # Company-page reads may use a teammate's connection. Disconnecting or
        # changing one may do so only for workspace admins.
        def shared_integration_allowed?
          return true if %w[sync analytics mentions organizations].include?(action_name)

          current_membership&.role_admin? || false
        end

        def oauth_state
          encode_oauth_state(
            user_id: current_user.id,
            workspace_id: current_workspace.id
          )
        end
      end
    end
  end
end
