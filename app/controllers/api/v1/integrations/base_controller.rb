
# frozen_string_literal: true
module Api
module V1
module Integrations
class BaseController < Api::V1::BaseController
before_action :set_current_workspace, if: :workspace_scoped?

    private

    # Find the integration for the current platform scoped to the workspace  
    def current_integration  
      @current_integration ||= begin  
        platform = controller_platform  
        current_workspace.integrations.find_by!(platform: platform, status: :active)  
      end  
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

# Controller: Integrations::BaseController
# Base controller for OAuth integration flows (LinkedIn, Slack, Twitter).
# Skips Pundit verification since integration auth uses OAuth state tokens.
module Api
  module V1
    module Integrations
      class BaseController < Api::V1::BaseController
        before_action :set_current_workspace, if: :workspace_scoped?

        # Skip Pundit - integration controllers use OAuth state + workspace
        # membership checks via set_current_workspace and require_integration
        skip_after_action :verify_authorized
        skip_after_action :verify_policy_scoped

        private

        # Find the integration for the current platform scoped to the workspace
        def current_integration
          @current_integration ||= begin
            platform = controller_platform
            current_workspace.integrations.find_by!(platform: platform, status: :active)
          end
    # Decode and verify OAuth state token  
    # Encode OAuth state as a signed, encrypted token  
        end

        # Require that the integration exists and is active
        def require_integration
          current_integration
        rescue ActiveRecord::RecordNotFound
          render json: {
            error: {
              code: "integration_not_found",
              message: "No active #{controller_platform} integration found for this workspace."
            }
          }, status: :not_found
        end

        def integration_connected?
          current_workspace.integrations.exists?(platform: controller_platform, status: :active)
        end

        def controller_platform
module Api
  module V1
    module Integrations
      # Base controller for all integration controllers (LinkedIn, Slack, Twitter).
      # Provides shared OAuth state encoding/decoding and integration lookup helpers.
      #
      # SECURITY: OAuth state handling uses server-side session storage keyed by a
      # random nonce to prevent IDOR attacks. The state parameter sent to the OAuth
      # provider contains only a signed nonce -- never user_id or workspace_id.
      class BaseController < Api::V1::BaseController
        before_action :set_current_workspace, if: :workspace_scoped?

        private

        # Find the integration for the current platform scoped to the workspace
        def current_integration
          @current_integration ||= begin
            platform = controller_platform
            current_workspace.integrations.find_by!(platform: platform, status: :active)
          end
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

        def encode_oauth_state(data)
          payload = data.merge(timestamp: Time.current.to_i)
          Rails.application.message_verifier(:oauth_state).generate(payload)
        end

        def decode_oauth_state(state)
          return nil if state.blank?
          data = Rails.application.message_verifier(:oauth_state).verify(state)
      # Reject states older than 10 minutes  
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

# Controller: Integrations::BaseController
# Base controller for OAuth integration flows (LinkedIn, Slack, Twitter).
# Skips Pundit verification since integration auth uses OAuth state tokens.
module Api
  module V1
    module Integrations
      class BaseController < Api::V1::BaseController
        before_action :set_current_workspace, if: :workspace_scoped?

        # Skip Pundit - integration controllers use OAuth state + workspace
        # membership checks via set_current_workspace and require_integration
        skip_after_action :verify_authorized
        skip_after_action :verify_policy_scoped

        private

        # Find the integration for the current platform scoped to the workspace
        def current_integration
          @current_integration ||= begin
            platform = controller_platform
            current_workspace.integrations.find_by!(platform: platform, status: :active)
          end
        end

        # Require that the integration exists and is active
        def require_integration
          current_integration
        rescue ActiveRecord::RecordNotFound
          render json: {
            error: {
              code: "integration_not_found",
              message: "No active #{controller_platform} integration found for this workspace."
            }
          }, status: :not_found
        end

        def integration_connected?
          current_workspace.integrations.exists?(platform: controller_platform, status: :active)
        end

        def controller_platform
module Api
  module V1
    module Integrations
      # Base controller for all integration controllers (LinkedIn, Slack, Twitter).
      # Provides shared OAuth state encoding/decoding and integration lookup helpers.
      #
      # SECURITY: OAuth state handling uses server-side session storage keyed by a
      # random nonce to prevent IDOR attacks. The state parameter sent to the OAuth
      # provider contains only a signed nonce -- never user_id or workspace_id.
      class BaseController < Api::V1::BaseController
        before_action :set_current_workspace, if: :workspace_scoped?

        private

        # Find the integration for the current platform scoped to the workspace
        def current_integration
          @current_integration ||= begin
            platform = controller_platform
            current_workspace.integrations.find_by!(platform: platform, status: :active)
          end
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

        def encode_oauth_state(data)
          payload = data.merge(timestamp: Time.current.to_i)
          Rails.application.message_verifier(:oauth_state).generate(payload)
        end

        def decode_oauth_state(state)
          return nil if state.blank?
          data = Rails.application.message_verifier(:oauth_state).verify(state)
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

module Api
  module V1
    module Integrations
      # Base controller for all integration controllers (LinkedIn, Slack, Twitter).
      # Provides shared OAuth state encoding/decoding and integration lookup helpers.
      #
      # SECURITY: OAuth state handling uses server-side session storage keyed by a
      # random nonce to prevent IDOR attacks. The state parameter sent to the OAuth
      # provider contains only a signed nonce -- never user_id or workspace_id.
      class BaseController < Api::V1::BaseController
        before_action :set_current_workspace, if: :workspace_scoped?

        private

        # Find the integration for the current platform scoped to the workspace
        def current_integration
          @current_integration ||= begin
            platform = controller_platform
            current_workspace.integrations.find_by!(platform: platform, status: :active)
          end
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

      data.with_indifferent_access  
    rescue ActiveSupport::MessageVerifier::InvalidSignature  
      Rails.logger.warn("[OAuth] Invalid state signature")  
      nil  
    end  
  end  
end  
end
end
