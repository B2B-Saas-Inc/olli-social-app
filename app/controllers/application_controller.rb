# frozen_string_literal: true

# Base controller for all API endpoints. Handles authentication (via Devise JWT
# and API keys), authorization (via Pundit), and common error handling.
#
# Includes ImpersonationGuard to automatically block impersonation tokens
# from accessing sensitive endpoints (password changes, billing, etc.).
class ApplicationController < ActionController::API
  include Devise::Controllers::Helpers
  include Pundit::Authorization
  include Pagy::Backend

  before_action :authenticate_user!
  before_action :reject_disabled_user!

  rescue_from ActiveRecord::RecordNotFound, with: :not_found
  rescue_from ActiveRecord::RecordInvalid, with: :unprocessable_entity_error
  rescue_from ActionController::ParameterMissing, with: :bad_request
  rescue_from Pundit::NotAuthorizedError, with: :forbidden
  rescue_from JWT::DecodeError, with: :unauthorized_error
  rescue_from JWT::ExpiredSignature, with: :unauthorized_error

  private

  # Override Devise's authenticate_user! to also accept API keys.
  #
  # Checks Authorization: Bearer olli_sk_... and X-API-Key headers
  # before falling through to the JWT strategy.
  #
  # MEDIUM-9 fix: Reject disabled users at the API key authentication
  # level, before they can access any protected resources.
  include ImpersonationGuard

  before_action :authenticate_user!

# Specific exception handlers (most specific first)
rescue_from ActiveRecord::RecordNotFound, with: :not_found
rescue_from ActiveRecord::RecordInvalid, with: :unprocessable_entity_error
rescue_from ActionController::ParameterMissing, with: :bad_request
rescue_from Pundit::NotAuthorizedError, with: :forbidden
rescue_from JWT::DecodeError, with: :unauthorized_error
rescue_from JWT::ExpiredSignature, with: :unauthorized_error

# Global catch-all for unhandled exceptions.
# Logs the full error details server-side for debugging, but returns
# only a generic error message to the client to prevent information
# leakage (stack traces, model names, SQL fragments, etc.).
rescue_from StandardError, with: :internal_server_error

private

  # Override Devise's authenticate_user! to also accept API keys.
  # Checks Authorization: Bearer olli_sk_... and X-API-Key headers
  # before falling through to the JWT strategy.
  def authenticate_user!
    if (raw_token = extract_api_key_token)
      api_key = ApiKey.authenticate(raw_token)
      if api_key
        # Block disabled users from authenticating via API keys (MEDIUM-9).
        if api_key.user.disabled_at.present?
          return render json: {
            error: { code: "account_suspended", message: "Account suspended" }
          }, status: :unauthorized
        end
        api_key.update_column(:last_used_at, Time.current)
        warden.set_user(api_key.user, scope: :user, store: false)
        return
      else
        return unauthorized_error
      end
    end
    super
  end

  # After authentication (JWT or API key), check whether the user's
  # account has been disabled/suspended. This catches the case where a
  # valid JWT was issued before the account was disabled.
  #
  # Controllers that skip authenticate_user! (like OmniAuth callbacks)
  # must implement their own disabled check.
  def reject_disabled_user!
    return unless current_user
    return if current_user.disabled_at.blank?

    render json: {
      error: { code: "account_suspended", message: "Account suspended" }
    }, status: :unauthorized
  end

  # Extract an API key token from the Authorization or X-API-Key header.
  #
  # @return [String, nil] the raw API key token, or nil if not present
  def extract_api_key_token
    auth_header = request.headers["Authorization"]
    if auth_header&.start_with?("Bearer olli_sk_")
      return auth_header.delete_prefix("Bearer ")
    end
    request.headers["X-API-Key"].presence
  end

  # Render a 404 JSON response.
  def not_found(exception = nil)
    render json: {
      error: {
        code: "not_found",
        message: exception&.message || "Resource not found"
      }
    }, status: :not_found
  end

  # Render a 422 JSON response for validation failures.
  def unprocessable_entity_error(exception)
    render json: {
      error: {
        code: "unprocessable_entity",
        message: "Validation failed",
        details: exception.record&.errors&.full_messages || [exception.message]
      }
    }, status: :unprocessable_entity
  end

  # Render a 400 JSON response for missing parameters.
  def bad_request(exception)
    render json: {
      error: {
        code: "bad_request",
        message: exception.message
      }
    }, status: :bad_request
  end

  # Render a 403 JSON response for authorization failures.
  def forbidden(_exception = nil)
    render json: {
      error: {
        code: "forbidden",
        message: "You do not have permission to perform this action"
      }
    }, status: :forbidden
  end

  # Render a 401 JSON response for unauthenticated requests.
  def unauthorized_error(_exception = nil)
    render json: {
      error: {
        code: "unauthorized",
        message: "You must be signed in to perform this action"
      }
    }, status: :unauthorized
  end

  # Generic error renderer for controller use.
  def render_error(message, status: :unprocessable_entity, code: nil, details: nil)
    render json: {
      error: {
        code: code || status.to_s,
        message: message,
        details: details
      }.compact
    }, status: status
  end

  # Generic success renderer for controller use.
  def render_success(data = nil, message: nil, status: :ok)
    body = {}
    body[:data] = data if data
    body[:message] = message if message
    render json: body, status: status
  end

  # Append user/workspace info to Lograge structured logging.
  def append_info_to_payload(payload)
    super
    payload[:user_id] = warden.user&.id rescue nil
    payload[:workspace_id] = @current_workspace&.id
  end
  end

# Extracts API key token from the Authorization or X-API-Key headers.
def extract_api_key_token
  auth_header = request.headers["Authorization"]
  if auth_header&.start_with?("Bearer olli_sk_")
    return auth_header.delete_prefix("Bearer ")
  end

# Handles ActiveRecord::RecordNotFound with a generic 404 response.
# Does not expose model names or query details.
def not_found(_exception = nil)
  render json: {
    error: {
      code: "not_found",
      message: "Resource not found"
    }
  }, status: :not_found
end

# Handles ActiveRecord::RecordInvalid with validation error details.
# Only exposes model validation messages (safe user-facing strings),
# not internal exception messages.
def unprocessable_entity_error(exception)
  render json: {
    error: {
      code: "unprocessable_entity",
      message: "Validation failed",
      details: exception.record&.errors&.full_messages || []
    }
  }, status: :unprocessable_entity
end

# Handles ActionController::ParameterMissing with a safe message.
# Extracts only the parameter name, not the full exception trace.
def bad_request(exception)
  # Only expose which parameter is missing, not internal details
  param_name = exception.param rescue "required parameter"
  render json: {
    error: {
      code: "bad_request",
      message: "Missing parameter: #{param_name}"
    }
  }, status: :bad_request
end

# Handles Pundit::NotAuthorizedError with a generic 403 response.
def forbidden(_exception = nil)
  render json: {
    error: {
      code: "forbidden",
      message: "You do not have permission to perform this action"
    }
  }, status: :forbidden
end

# Handles JWT authentication errors with a generic 401 response.
def unauthorized_error(_exception = nil)
  render json: {
    error: {
      code: "unauthorized",
      message: "You must be signed in to perform this action"
    }
  }, status: :unauthorized
end

# Global catch-all handler for unhandled exceptions.
# Logs the full error with class, message, and backtrace server-side
# for debugging, but returns only a generic message to the client.
# This prevents leakage of stack traces, SQL fragments, model names,
# or internal service details through error responses.
def internal_server_error(exception)
  Rails.logger.error(
    "[UnhandledException] #{exception.class}: #{exception.message}\n" \
    "#{exception.backtrace&.first(10)&.join("\n")}"
  )
  render json: {
    error: {
      code: "internal_error",
      message: "An internal error occurred. Please try again later."
    }
  }, status: :internal_server_error
end

# Helper to render structured error responses throughout controllers.
# Accepts a user-facing message, status, and optional error code.
def render_error(message, status: :unprocessable_entity, code: nil, details: nil)
  render json: {
    error: {
      code: code || status.to_s,
      message: message,
      details: details
    }.compact
  }, status: status
end

# Helper to render structured success responses.
def render_success(data = nil, message: nil, status: :ok)
  body = {}
  body[:data] = data if data
  body[:message] = message if message
  render json: body, status: status
end

# Append user/workspace info to Lograge for structured logging.
def append_info_to_payload(payload)
  super
  payload[:user_id] = warden.user&.id rescue nil
  payload[:workspace_id] = @current_workspace&.id
end
end
