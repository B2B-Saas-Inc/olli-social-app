# frozen_string_literal: true

module OAuth
  # POST /oauth/register: dynamic client registration (RFC 7591). Open to
  # anyone, because MCP clients register themselves; a client has no secret and
  # no access until a person consents to it.
  class RegistrationsController < BaseController
    def create
      client = AgentOAuthClient.new(
        name: params[:client_name].presence || "MCP client",
        redirect_uris: Array(params[:redirect_uris]).map(&:to_s),
        client_uri: params[:client_uri].presence,
        logo_uri: params[:logo_uri].presence
      )
      unless client.save
        return render json: { error: "invalid_client_metadata", error_description: client.errors.full_messages.to_sentence },
                      status: :bad_request
      end

      no_store
      render json: {
        client_id: client.id,
        client_id_issued_at: client.created_at.to_i,
        client_name: client.name,
        redirect_uris: client.redirect_uris,
        grant_types: %w[authorization_code refresh_token],
        response_types: %w[code],
        token_endpoint_auth_method: "none"
      }, status: :created
    end
  end
end
