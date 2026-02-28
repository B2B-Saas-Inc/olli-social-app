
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

    # Determine the platform from the controller namespace  
    def controller_platform
      # Extract from controller name: Api::V1::Integrations::LinkedinController -> "linkedin"
      self.class.name.demodulize.sub("Controller", "").downcase
    rescue StandardError
      params[:platform] || "unknown"
    end

    # Encode OAuth state as a signed, encrypted token  
    def encode_oauth_state(data)  
      payload = data.merge(timestamp: Time.current.to_i)  
      Rails.application.message_verifier(:oauth_state).generate(payload)  
    end

    # Decode and verify OAuth state token  
    def decode_oauth_state(state)  
      return nil if state.blank?

      data = Rails.application.message_verifier(:oauth_state).verify(state)

      # Reject states older than 10 minutes  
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
