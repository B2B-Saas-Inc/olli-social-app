# frozen_string_literal: true

class ApplicationController < ActionController::API
  include Devise::Controllers::Helpers
  include Pundit::Authorization
  include Pagy::Backend
  include ErrorResponse

  before_action :authenticate_user!
  before_action :reject_disabled_user!
  include ImpersonationGuard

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
  def authenticate_user!
    return authenticate_agent_token! if agent_token_request?

    if (raw_token = extract_api_key_token)
      api_key = ApiKey.authenticate(raw_token)
      return render_unauthorized unless api_key

      # Block disabled users from authenticating via API keys (MEDIUM-9).
      if api_key.user.disabled_at.present?
        return render json: {
          error: { code: "account_suspended", message: "Account suspended" }
        }, status: :unauthorized
      end
      if api_key.newsletter_workspace_id
        @newsletter_key = api_key
        scope = api_key.newsletter_workspace_id
        discovery = controller_path == "api/v1/newsletter_destinations" && action_name == "show"
        allowed = { "api/v1/mentions" => %w[create], "api/v1/drafts" => %w[create show] }
        scoped = request.path_parameters[:workspace_id] == scope && allowed.fetch(controller_path, []).include?(action_name)
        return forbidden unless (discovery || scoped) && api_key.user.workspace_memberships.active_members.admins.exists?(workspace_id: scope)
      end
      api_key.update_column(:last_used_at, Time.current)
      warden.set_user(api_key.user, scope: :user, store: false)
      return

    end
    super
  end

  # An access token an AI agent got through OAuth (see AgentOAuth). It acts as
  # the person who consented, under the rules for API keys.
  def agent_token_request?
    request.headers["Authorization"].to_s.start_with?("Bearer #{AgentOAuthToken::ACCESS_PREFIX}")
  end

  def authenticate_agent_token!
    token = AgentOAuthToken.authenticate(request.headers["Authorization"].delete_prefix("Bearer "))
    return render_unauthorized unless token

    if token.user.disabled_at.present?
      return render json: {
        error: { code: "account_suspended", message: "Account suspended" }
      }, status: :unauthorized
    end
    token.touch_last_used
    warden.set_user(token.user, scope: :user, store: false)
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
    return auth_header.delete_prefix("Bearer ") if auth_header&.start_with?("Bearer olli_sk_")

    request.headers["X-API-Key"].presence
  end

  # -- Rescue handler methods (delegate to ErrorResponse concern) --

  # The exception message names the model and the query, so it is not repeated.
  def not_found(_exception = nil)
    render_not_found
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

  # Append user/workspace info to Lograge structured logging.
  def append_info_to_payload(payload)
    super
    payload[:user_id] = begin
      warden.user&.id
    rescue StandardError
      nil
    end
    payload[:workspace_id] = @current_workspace&.id
  end
end
