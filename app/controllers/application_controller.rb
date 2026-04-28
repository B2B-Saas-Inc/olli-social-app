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
  include ImpersonationGuard

  before_action :authenticate_user!

  rescue_from ActiveRecord::RecordNotFound, with: :not_found
  rescue_from ActiveRecord::RecordInvalid, with: :unprocessable_entity_error
  rescue_from ActionController::ParameterMissing, with: :bad_request
  rescue_from Pundit::NotAuthorizedError, with: :forbidden
  rescue_from JWT::DecodeError, with: :unauthorized_error
  rescue_from JWT::ExpiredSignature, with: :unauthorized_error

  private

  # Override Devise's authenticate_user! to also accept API keys.
  # Checks Authorization: Bearer olli_sk_... and X-API-Key headers
  # before falling through to the JWT strategy.
  def authenticate_user!
    if (raw_token = extract_api_key_token)
      api_key = ApiKey.authenticate(raw_token)
      if api_key
        api_key.update_column(:last_used_at, Time.current)
        warden.set_user(api_key.user, scope: :user, store: false)
        return
      else
        return unauthorized_error
      end
    end
    super
  end

  # Extracts API key tokens from the Authorization or X-API-Key header.
  def extract_api_key_token
    auth_header = request.headers["Authorization"]
    if auth_header&.start_with?("Bearer olli_sk_")
      return auth_header.delete_prefix("Bearer ")
    end
    request.headers["X-API-Key"].presence
  end

  # Renders a 404 Not Found response.
  def not_found(exception = nil)
    render json: {
      error: {
        code: "not_found",
        message: exception&.message || "Resource not found"
      }
    }, status: :not_found
  end

  # Renders a 422 Unprocessable Entity response with validation errors.
  def unprocessable_entity_error(exception)
    render json: {
      error: {
        code: "unprocessable_entity",
        message: "Validation failed",
        details: exception.record&.errors&.full_messages || [exception.message]
      }
    }, status: :unprocessable_entity
  end

  # Renders a 400 Bad Request response.
  def bad_request(exception)
    render json: {
      error: {
        code: "bad_request",
        message: exception.message
      }
    }, status: :bad_request
  end

  # Renders a 403 Forbidden response.
  def forbidden(_exception = nil)
    render json: {
      error: {
        code: "forbidden",
        message: "You do not have permission to perform this action"
      }
    }, status: :forbidden
  end

  # Renders a 401 Unauthorized response.
  def unauthorized_error(_exception = nil)
    render json: {
      error: {
        code: "unauthorized",
        message: "You must be signed in to perform this action"
      }
    }, status: :unauthorized
  end

  # Renders a generic error response.
  def render_error(message, status: :unprocessable_entity, code: nil, details: nil)
    render json: {
      error: {
        code: code || status.to_s,
        message: message,
        details: details
      }.compact
    }, status: status
  end

  # Renders a generic success response.
  def render_success(data = nil, message: nil, status: :ok)
    body = {}
    body[:data] = data if data
    body[:message] = message if message
    render json: body, status: status
  end

  # Append user/workspace info to Lograge for request logging.
  def append_info_to_payload(payload)
    super
    payload[:user_id] = warden.user&.id rescue nil
    payload[:workspace_id] = @current_workspace&.id
  end
end
