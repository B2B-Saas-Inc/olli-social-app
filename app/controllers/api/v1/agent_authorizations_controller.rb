# frozen_string_literal: true

module Api
  module V1
    # The consent step of agent sign-in (see AgentOAuth). The web app's
    # /oauth/authorize page reads the request here and posts the person's answer.
    # Only a person's own web session may consent: not an API key, not an agent
    # token, not an admin impersonating them.
    class AgentAuthorizationsController < BaseController
      before_action :require_web_session!
      skip_after_action :verify_authorized

      rescue_from AgentOAuth::Error do |error|
        render_error(error.message, status: :bad_request, code: error.code)
      end

      # GET /v1/oauth/authorization?client_id=&redirect_uri=&code_challenge=&code_challenge_method=
      def show
        client = validated_client
        render json: {
          data: {
            client_name: client.name, client_uri: client.client_uri,
            redirect_host: client.redirect_host(params[:redirect_uri]),
            user_email: current_user.email
          }
        }
      end

      # POST /v1/oauth/authorization, with the same parameters and approve: true|false.
      def create
        client = validated_client
        approved = ActiveModel::Type::Boolean.new.cast(params[:approve])
        redirect_to = if approved
                        AgentOAuth.approve!(user: current_user, client: client, redirect_uri: params[:redirect_uri],
                                            code_challenge: params[:code_challenge], state: params[:state],
                                            resource: params[:resource], issuer: AgentOAuth.issuer(request))
                      else
                        AgentOAuth.denial(redirect_uri: params[:redirect_uri], state: params[:state],
                                          issuer: AgentOAuth.issuer(request))
                      end
        render json: { data: { redirect_to: redirect_to } }
      end

      private

      def validated_client
        AgentOAuth.validate_request!(
          client_id: params[:client_id], redirect_uri: params[:redirect_uri],
          code_challenge: params[:code_challenge], code_challenge_method: params[:code_challenge_method],
          response_type: params.fetch(:response_type, "code")
        )
      end

      def require_web_session!
        forbidden if api_key_request? || impersonator_id
      end
    end
  end
end
