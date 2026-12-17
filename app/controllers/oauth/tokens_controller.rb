# frozen_string_literal: true

module OAuth
  # POST /oauth/token and POST /oauth/revoke.
  class TokensController < BaseController
    before_action :no_store

    def create
      tokens =
        case params[:grant_type]
        when "authorization_code"
          AgentOAuth.exchange_code!(
            client_id: params.require(:client_id), code: params.require(:code),
            redirect_uri: params.require(:redirect_uri), code_verifier: params.require(:code_verifier)
          )
        when "refresh_token"
          AgentOAuth.refresh!(client_id: params.require(:client_id), refresh_token: params.require(:refresh_token))
        else
          raise AgentOAuth::Error.new("unsupported_grant_type", "Use authorization_code or refresh_token.")
        end

      render json: {
        access_token: tokens.access_token, token_type: "Bearer", expires_in: tokens.expires_in,
        refresh_token: tokens.refresh_token, scope: "olli"
      }
    end

    def revoke
      AgentOAuth.revoke(params.require(:token))
      head :ok
    end
  end
end
