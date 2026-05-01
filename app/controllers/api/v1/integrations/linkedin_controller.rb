# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class LinkedinController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_integration, only: %i[disconnect sync organizations select_organization analytics mentions]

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
          state = decode_oauth_state(params[:state])
          return render_error("Invalid OAuth state", status: :bad_request, code: "invalid_state") unless state

          user = User.find(state[:user_id])
          workspace = user.workspaces.find(state[:workspace_id])

          oauth = ::Linkedin::OAuthService.new
          token_data = oauth.exchange_code(params[:code])

          integration = workspace.integrations.find_or_initialize_by(
            platform: "linkedin",
            user: user
          )

          profile = ::Linkedin::ProfileService.new(token_data[:access_token]).fetch_profile

          integration.assign_attributes(
            access_token: token_data[:access_token],
            refresh_token: token_data[:refresh_token],
            token_expires_at: token_data[:expires_at],
            scopes: token_data[:scope],
            status: :active,
            connected_at: Time.current,
            platform_settings: {
              linkedin_user_id: profile[:id],
              display_name: profile[:display_name],
              email: profile[:email],
              profile_picture_url: profile[:profile_picture_url]
            }
          )

          integration.save!
          OnboardingService.new(user, workspace).complete_step("integration_connected")

          redirect_to "#{ENV.fetch("FRONTEND_URL")}/app/#{workspace.slug}/settings?tab=integrations&platform=linkedin&status=connected",
                      allow_other_host: true
        rescue StandardError => e
          Rails.logger.error("LinkedIn OAuth callback failed: #{e.message}")
          workspace_slug = workspace&.slug
          base_path = workspace_slug ? "/app/#{workspace_slug}/settings" : "/settings"
          redirect_to "#{ENV.fetch("FRONTEND_URL")}#{base_path}?tab=integrations&platform=linkedin&status=error&message=#{CGI.escape(e.message)}",
                      allow_other_host: true
        end

        # DELETE /api/v1/workspaces/:workspace_id/integrations/linkedin/disconnect
        def disconnect
          current_integration.update!(status: :inactive, access_token: nil, refresh_token: nil, token_expires_at: nil)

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

          render json: {
            data: { updated: true, organization_id: params[:organization_id] },
            meta: {}
          }, status: :ok
        end

        # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/analytics
        def analytics
          service = ::Linkedin::PostService.new(current_integration)

          analytics_data = service.fetch_analytics(
            organization_id: params[:organization_id],
            start_date: params[:start_date],
            end_date: params[:end_date]
          )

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
