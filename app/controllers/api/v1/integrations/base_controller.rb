# frozen_string_literal: true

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
