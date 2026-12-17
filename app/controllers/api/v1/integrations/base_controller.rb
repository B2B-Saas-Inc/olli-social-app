# frozen_string_literal: true

module Api
  module V1
    module Integrations
      # Base controller for all integration controllers (LinkedIn, Slack, Twitter).
      # Provides shared OAuth state encoding/decoding and integration lookup helpers.
      #
      # SECURITY: Pundit is skipped here, so every action requires an active
      # membership, from superadmins too: set_current_workspace lets them in
      # without one.
      #
      # SECURITY: OAuth state handling uses server-side session storage keyed by a
      # random nonce to prevent IDOR attacks. The state parameter sent to the OAuth
      # provider contains only a signed nonce -- never user_id or workspace_id.
      class BaseController < Api::V1::BaseController
        # Subclasses must not redeclare this: that would move it behind their
        # own filters. The OAuth callback has no signed-in user, and checks the
        # member named in its state instead.
        before_action :require_active_membership, unless: -> { action_name == "callback" }

        # Skip Pundit - integration controllers use OAuth state + the active
        # membership check above and require_integration
        skip_after_action :verify_authorized
        skip_after_action :verify_policy_scoped

        private

        # Only the owner can request inbox permissions, for this exact identity:
        # an admin for the chosen company account, any member for their own profile.
        def mailbox_access(workspace, user, account_id, identity = nil)
          return {} unless account_id

          account = workspace.social_accounts.find(account_id)
          flags = FeatureFlagService.flags_for(workspace: workspace, user: user)
          member = workspace.workspace_memberships.active_members.find_by(user: user)
          scopes = CompanyMailbox.requested(account)
          unless member && flags["social_inbox"] == true && flags["company_social_inbox"] == true &&
                 account.platform == controller_platform && account.user_id == user.id &&
                 (!identity || account.external_id == identity) && scopes.any? && CompanyMailbox.owned?(account) &&
                 (account.account_type != "organization" || member.role_admin?)
            raise ::Social::PublishError, "Reconnect the account this inbox belongs to."
          end

          { mailbox_account_id: account.id, mailbox_scopes: scopes }
        end

        def verify_mailbox!(state, workspace, user, identity)
          return unless state[:mailbox_account_id]

          access = mailbox_access(workspace, user, state[:mailbox_account_id], identity)
          raise ::Social::PublishError, "Mailbox access changed." unless access[:mailbox_scopes] == state[:mailbox_scopes]
        end

        # The signed-in member's own connection for this platform, falling back
        # to a workspace-wide one where #shared_integration_allowed? permits it.
        def current_integration
          @current_integration ||= begin
            # Where more than active ones are allowed, active ones still go first.
            scope = current_workspace.integrations.where(platform: controller_platform, status: integration_statuses)
                                     .order(:status)
            scope.find_by(user: current_user) ||
              (shared_integration_allowed? ? scope.order(:connected_at).first! : raise(ActiveRecord::RecordNotFound))
          end
        end

        # The connections #current_integration may pick from.
        def integration_statuses
          %i[active]
        end

        # Slack is installed once per workspace, so everyone shares it.
        def shared_integration_allowed?
          true
        end

        def require_active_membership
          return if current_user.member_of?(current_workspace)

          forbidden
        end

        # A member can be deactivated, or their account suspended, while the
        # sign-in is open at the provider.
        def ensure_active_member!(user, workspace)
          raise ::Social::PublishError, "Your account is suspended." if user.disabled_at.present?
          return if user.member_of?(workspace)

          raise ::Social::PublishError, "Your membership in this workspace is not active."
        end

        def require_configured_provider
          return if ::Social::Providers.configured?(controller_platform)

          name = ::Social::PostRules::NAMES.fetch(controller_platform)
          render_error("#{name} connections are not set up on this server yet.", code: "platform_not_configured")
        end

        # Shared OAuth callback: verifies the state, yields [state, user,
        # workspace] to build the connection, then returns the browser to
        # Settings with the outcome.
        def complete_oauth
          state = decode_oauth_state(params[:state])
          return redirect_to_settings(nil, error: "That sign-in link expired. Try connecting again.") unless state

          user = User.find(state[:user_id])
          workspace = user.workspaces.find(state[:workspace_id])
          ensure_active_member!(user, workspace)
          if params[:error].present?
            message = params[:error_description].presence || "The connection was cancelled."
            return redirect_to_settings(workspace, error: message)
          end

          yield state, user, workspace

          OnboardingService.new(user, workspace).complete_step("integration_connected")
          redirect_to_settings(workspace)
        rescue StandardError => e
          message = ::Social::ErrorMessage.from(e)
          Rails.logger.error("[OAuth] #{controller_platform} callback failed: #{e.class}: #{message}")
          Rails.error.report(e, handled: true, context: { user_id: user&.id, feature: "oauth_callback" })
          redirect_to_settings(workspace, error: message)
        end

        def redirect_to_settings(workspace, error: nil)
          path = workspace ? "/app/#{workspace.slug}/settings" : "/settings"
          query = { tab: "integrations", platform: controller_platform, status: error ? "error" : "connected" }
          query[:message] = error.truncate(200) if error

          redirect_to "#{ENV.fetch("FRONTEND_URL")}#{path}?#{query.to_query}", allow_other_host: true
        end

        # Require that the integration exists and is active
        def require_integration
          current_integration
        rescue ActiveRecord::RecordNotFound
          render json: {
            error: {
              code: "integration_not_found",
              message: "No active #{controller_platform} integration found for this workspace. Please connect your account first."
            }
          }, status: :not_found
        end

        # Check if integration is connected
        def integration_connected?
          current_workspace.integrations.exists?(platform: controller_platform, status: :active)
        end

        # Determine the platform from the controller namespace
        def controller_platform
          # Extract from controller name: Api::V1::Integrations::LinkedinController -> "linkedin"
          self.class.name.demodulize.sub("Controller", "").downcase
        rescue StandardError
          params[:platform] || "unknown"
        end

        # Encode OAuth state as a signed nonce with server-side session storage.
        #
        # Instead of embedding user_id/workspace_id directly in the state parameter
        # (which would allow IDOR attacks), we:
        # 1. Generate a cryptographically random nonce
        # 2. Store the sensitive data (user_id, workspace_id) in the Rails cache
        #    keyed by the nonce, with a 10-minute TTL
        # 3. Sign the nonce with Rails message_verifier to prevent tampering
        # 4. Return only the signed nonce as the OAuth state parameter
        #
        # On callback, the nonce is verified, the session data is retrieved from
        # the cache (single-use: deleted after read), and the user_id/workspace_id
        # are extracted server-side.
        def encode_oauth_state(data)
          # Generate a cryptographically secure random nonce
          nonce = SecureRandom.hex(32)

          # Store the sensitive payload in the cache, keyed by the nonce.
          # The cache entry expires after 10 minutes to limit the replay window.
          cache_key = "oauth_state_nonce:#{nonce}"
          payload = data.merge(timestamp: Time.current.to_i)
          Rails.cache.write(cache_key, payload, expires_in: 10.minutes)

          # Sign the nonce so it cannot be forged or tampered with
          Rails.application.message_verifier(:oauth_state).generate(nonce)
        end

        # Decode and verify OAuth state token from the callback.
        #
        # 1. Verify the signed nonce (rejects tampered/forged values)
        # 2. Look up the session data in the cache using the nonce
        # 3. Delete the cache entry (single-use to prevent replay attacks)
        # 4. Validate the timestamp (reject states older than 10 minutes)
        # 5. Return the original payload (user_id, workspace_id, etc.)
        def decode_oauth_state(state)
          return nil if state.blank?

          # Verify the signature on the nonce
          nonce = Rails.application.message_verifier(:oauth_state).verify(state)

          # Retrieve the session data from the cache
          cache_key = "oauth_state_nonce:#{nonce}"
          data = Rails.cache.read(cache_key)

          # If the nonce is not found, it was either already used or expired
          if data.nil?
            Rails.logger.warn("[OAuth] State nonce not found or already used: #{nonce[0..8]}...")
            return nil
          end

          # Delete the cache entry immediately to enforce single-use
          Rails.cache.delete(cache_key)

          # Validate the timestamp as an additional safeguard
          if data[:timestamp] && (Time.current.to_i - data[:timestamp]) > 600
            Rails.logger.warn("[OAuth] State token expired")
            return nil
          end

          data.with_indifferent_access
        rescue ActiveSupport::MessageVerifier::InvalidSignature
          Rails.logger.warn("[OAuth] Invalid state signature")
          nil
        end
      end
    end
  end
end
