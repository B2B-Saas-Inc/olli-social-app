# frozen_string_literal: true

class ApplicationController < ActionController::API
  include Devise::Controllers::Helpers
  include Pundit::Authorization
  include Pagy::Backend
  include ErrorResponse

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
        return render_unauthorized
      end
    end
    super
  end

  def extract_api_key_token
    auth_header = request.headers["Authorization"]
    if auth_header&.start_with?("Bearer olli_sk_")
      return auth_header.delete_prefix("Bearer ")
    end
    request.headers["X-API-Key"].presence
  end

  # -- Rescue handler methods (delegate to ErrorResponse concern) --

  def not_found(exception = nil)
    render_not_found(exception&.message || "Resource not found")
  end

  def unprocessable_entity_error(exception)
    if exception.respond_to?(:record) && exception.record&.errors.present?
      render_validation_error(exception.record.errors)
    else
      render_error(exception.message, status: :unprocessable_entity, code: "UNPROCESSABLE_ENTITY")
    end
  end

  def bad_request(exception)
    render_bad_request(exception.message)
  end

  def forbidden(_exception = nil)
    render_forbidden
  end

  def unauthorized_error(_exception = nil)
    render_unauthorized
  end

  def render_success(data = nil, message: nil, status: :ok)
    body = {}
    body[:data] = data if data
    body[:message] = message if message
    render json: body, status: status
  end

  # Append user/workspace info to Lograge
  def append_info_to_payload(payload)
    super
    payload[:user_id] = warden.user&.id rescue nil
    payload[:workspace_id] = @current_workspace&.id
  end
end
