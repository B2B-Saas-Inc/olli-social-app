# frozen_string_literal: true

# ImpersonationGuard is a controller concern that detects impersonation JWTs
# and blocks access to sensitive endpoints.
#
# When an admin generates an impersonation token via the admin panel, the JWT
# includes custom claims (impersonation: true, impersonated_by: admin_user_id).
# This concern checks for those claims and prevents impersonation tokens from
# being used on endpoints that could cause damage if misused:
#
# - Password changes (could lock out the real user)
# - Billing operations (could modify payment methods or subscriptions)
# - Superadmin operations (privilege escalation)
# - Session management (could invalidate the real user's sessions)
# - API key management (could create persistent backdoor access)
#
# Usage: This concern is included in ApplicationController so it runs on
# every authenticated request automatically.
module ImpersonationGuard
  extend ActiveSupport::Concern

  included do
    before_action :check_impersonation_restrictions
  end

  private

  # List of controller#action combinations that are blocked for impersonation tokens.
  # These represent sensitive operations that could cause harm if performed
  # by an impersonator rather than the actual account holder.
  BLOCKED_IMPERSONATION_ACTIONS = [
    # Password changes -- could lock out the real user
    "api/v1/auth/passwords#create",
    "api/v1/auth/passwords#update",
    # Session management -- could invalidate real user sessions
    "api/v1/auth/sessions#destroy",
    # Registration/account deletion -- destructive account operations
    "api/v1/auth/registrations#destroy",
    # Billing -- could modify payment methods or charge accounts
    "api/v1/billing#checkout",
    "api/v1/billing#portal",
    "api/v1/billing#trial",
    # Superadmin toggle -- privilege escalation
    "api/v1/admin/users#toggle_superadmin",
    # API key management -- could create persistent backdoor access
    "api/v1/api_keys#create",
    "api/v1/api_keys#destroy",
  ].freeze

  # Checks if the current request is made with an impersonation token and
  # whether the requested action is in the blocked list. If both conditions
  # are true, the request is rejected with 403 Forbidden and the attempt
  # is logged for security monitoring.
  def check_impersonation_restrictions
    return unless impersonation_token?

    controller_action = "#{controller_path}##{action_name}"

    if BLOCKED_IMPERSONATION_ACTIONS.include?(controller_action)
      # Log the blocked attempt for security monitoring
      Rails.logger.warn(
        "[ImpersonationGuard] Blocked impersonation token from accessing "         "#{controller_action}. Impersonator: #{impersonator_id}, "         "Target user: #{current_user&.id}"
      )

      render json: {
        error: {
          code: "impersonation_restricted",
          message: "Impersonation tokens cannot perform this action. "                    "Please sign in directly to access this feature."
        }
      }, status: :forbidden
    end
  end

  # Checks whether the current request is authenticated with an impersonation JWT.
  # Decodes the JWT from the Authorization header and checks for the
  # impersonation: true custom claim.
  def impersonation_token?
    return @_is_impersonation if defined?(@_is_impersonation)

    @_is_impersonation = begin
      token = extract_jwt_token
      return false unless token

      jwt_secret = ENV.fetch("DEVISE_JWT_SECRET_KEY") { Rails.application.credentials.devise_jwt_secret_key }

      # Decode without verification of expiry here -- Devise JWT middleware
      # already handles expiry. We only need to read the custom claims.
      payload, = JWT.decode(token, jwt_secret, true, algorithm: "HS256")
      payload["impersonation"] == true
    rescue JWT::DecodeError, JWT::ExpiredSignature
      false
    end
  end

  # Returns the admin user ID from the impersonation JWT claims.
  # Returns nil if the token is not an impersonation token.
  def impersonator_id
    return nil unless impersonation_token?

    token = extract_jwt_token
    return nil unless token

    jwt_secret = ENV.fetch("DEVISE_JWT_SECRET_KEY") { Rails.application.credentials.devise_jwt_secret_key }
    payload, = JWT.decode(token, jwt_secret, true, algorithm: "HS256")
    payload["impersonated_by"]
  rescue JWT::DecodeError
    nil
  end

  # Extracts the JWT token string from the Authorization header.
  # Returns nil if no Bearer token is present.
  def extract_jwt_token
    auth_header = request.headers["Authorization"]
    return nil unless auth_header&.start_with?("Bearer ")
    # Skip API key tokens (they start with "olli_sk_")
    token = auth_header.delete_prefix("Bearer ")
    return nil if token.start_with?("olli_sk_")
    token
  end
end
