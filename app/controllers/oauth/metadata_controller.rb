# frozen_string_literal: true

module OAuth
  # GET /.well-known/oauth-authorization-server (RFC 8414). Consent happens in
  # the web app, where the person is signed in; everything else is here.
  class MetadataController < BaseController
    def show
      issuer = AgentOAuth.issuer(request)
      render json: {
        issuer: issuer,
        authorization_endpoint: "#{AgentOAuth.frontend_url}/oauth/authorize",
        token_endpoint: "#{issuer}/oauth/token",
        registration_endpoint: "#{issuer}/oauth/register",
        revocation_endpoint: "#{issuer}/oauth/revoke",
        response_types_supported: %w[code],
        grant_types_supported: %w[authorization_code refresh_token],
        code_challenge_methods_supported: %w[S256],
        token_endpoint_auth_methods_supported: %w[none],
        revocation_endpoint_auth_methods_supported: %w[none],
        scopes_supported: %w[olli],
        authorization_response_iss_parameter_supported: true,
        service_documentation: "https://ollisocial.com/docs"
      }
    end
  end
end
