# frozen_string_literal: true

module OAuth
  # The OAuth endpoints an agent app calls directly, with no session: they are
  # public, and answer errors in the shape RFC 6749 sets.
  class BaseController < ActionController::API
    rescue_from AgentOAuth::Error do |error|
      render json: { error: error.code, error_description: error.message }, status: error.status
    end

    rescue_from ActionController::ParameterMissing do |error|
      render json: { error: "invalid_request", error_description: "#{error.param} is required." }, status: :bad_request
    end

    private

    # Tokens must never be cached (RFC 6749, section 5.1).
    def no_store
      response.headers["Cache-Control"] = "no-store"
      response.headers["Pragma"] = "no-cache"
    end
  end
end
