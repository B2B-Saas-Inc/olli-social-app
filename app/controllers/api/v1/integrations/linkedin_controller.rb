# frozen_string_literal: true

module Api
  module V1
    module Integrations
      # Handles LinkedIn OAuth integration lifecycle: authorization, callback,
      # disconnect, sync, and LinkedIn-specific API operations.
      #
      # SECURITY: The OAuth callback uses server-side session storage for the
      # state parameter (via encode_oauth_state/decode_oauth_state in BaseController)
      # to prevent IDOR attacks. User and workspace identity are never embedded
      # directly in the client-visible state token.
      class LinkedinController < Api::V1::Integrations::BaseController
        # The callback endpoint is called by LinkedIn's OAuth redirect -- no JWT
        # is present, so we skip authentication. The user identity comes from the
        # server-side session keyed by the state nonce.
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_integration, only: %i[disconnect sync organizations select_organization analytics mentions]

        # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/authorize
        # Initiates the LinkedIn OAuth flow by generating an authorization URL
        # with a secure state parameter.
        def authorize
          oauth = ::Linkedin::OAuthService.new
          url = oauth.authorization_url(state: oauth_state)

          render json: {
            data: { authorize_url: url },
            meta: {}
          }, status: :ok
        end

        # GET /api/v1/integrations/linkedin/callback
        # Handles the OAuth callback from LinkedIn. Validates the state parameter,
        # exchanges the authorization code for tokens, and creates/updates the
        # integration record.
        def callback
          # Decode and validate the state parameter using the server-side session.
          # This retrieves user_id and workspace_id from the cache (not from the
          # state token itself) and deletes the cache entry to prevent replay.
          state = decode_oauth_state(params[:state])
          return render_error("Invalid OAuth state", status: :bad_request, code: "invalid_state") unless state

          # Look up the user and workspace from the server-side session data.
          # These values were stored by encode_oauth_state during the authorize step
          # and are trustworthy because they came from the authenticated session.
          user = User.find(state[:user_id])
          workspace = user.workspaces.find(state[:workspace_id])

          # Exchange the authorization code for access and refresh tokens
          oauth = ::Linkedin::OAuthService.new
          token_data = oauth.exchange_code(params[:code])

          # Find or create the integration record for this user/workspace/platform
          integration = workspace.integrations.find_or_initialize_by(
            platform: "linkedin",
            user: user
          )

          # Fetch the LinkedIn user profile to store platform-specific metadata
          profile = ::Linkedin::ProfileService.new(token_data[:access_token]).fetch_profile

          # Update the integration with the new OAuth tokens and profile data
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

          # Mark the onboarding step as complete
          OnboardingService.new(user, workspace).complete_step("integration_connected")

          # Redirect back to the frontend settings page with success status
          redirect_to "#{ENV.fetch('FRONTEND_URL')}/app/#{workspace.slug}/settings?tab=integrations&platform=linkedin&status=connected",
                      allow_other_host: true
        rescue StandardError => e
          Rails.logger.error("LinkedIn OAuth callback failed: #{e.message}")
          workspace_slug = workspace&.slug
          base_path = workspace_slug ? "/app/#{workspace_slug}/settings" : "/settings"
          redirect_to "#{ENV.fetch('FRONTEND_URL')}#{base_path}?tab=integrations&platform=linkedin&status=error&message=#{CGI.escape(e.message)}",
                      allow_other_host: true
        end

        # DELETE /api/v1/workspaces/:workspace_id/integrations/linkedin/disconnect
        # Disconnects the LinkedIn integration by clearing tokens and setting status to inactive.
        def disconnect
          current_integration.update!(status: :inactive, access_token: nil, refresh_token: nil, token_expires_at: nil)

          render json: {
            data: { disconnected: true },
            meta: {}
          }, status: :ok
        end

        # POST /api/v1/workspaces/:workspace_id/integrations/linkedin/sync
        # Queues a background job to sync LinkedIn posts and analytics.
        def sync
          # perform_later -- sync takes 60+ seconds (100+ posts x 0.5s sleep + API calls).
          # perform_now blocks the Puma worker and causes browser timeout.
          LinkedinSyncJob.perform_later(current_workspace.id)

          render json: {
            data: { synced: true },
            meta: { message: "LinkedIn sync queued" }
          }, status: :ok
        end

        # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/organizations
        # Returns LinkedIn organizations the user has admin access to.
        def organizations
          service = ::Linkedin::OrganizationService.new(current_integration)

          orgs = service.fetch_organizations

          render json: {
            data: orgs,
            meta: { count: orgs.size }
          }, status: :ok
        end

        # PATCH /api/v1/workspaces/:workspace_id/integrations/linkedin/select_organization
        # Sets the selected LinkedIn organization for the workspace integration.
        def select_organization
          settings = (current_integration.platform_settings || {}).merge(
            "selected_organization_id"       => params[:organization_id],
            "selected_organization_name"     => params[:organization_name],
            "selected_organization_logo_url" => params[:organization_logo_url]
          )

          current_integration.update!(platform_settings: settings)

          render json: {
            data: { updated: true, organization_id: params[:organization_id] },
            meta: {}
          }, status: :ok
        end

        # GET /api/v1/workspaces/:workspace_id/integrations/linkedin/analytics
        # Returns LinkedIn analytics data for the connected organization.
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
        # Returns LinkedIn mentions for the connected organization.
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

        # Build the OAuth state parameter for the authorization redirect.
        # Uses encode_oauth_state from BaseController which stores user_id and
        # workspace_id in the server-side cache (not in the state token itself).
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
