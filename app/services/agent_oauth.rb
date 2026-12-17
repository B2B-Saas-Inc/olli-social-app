# frozen_string_literal: true

# The OAuth 2.1 authorization server that AI agents (Claude, ChatGPT and other
# MCP clients) sign people in through: authorization code with PKCE (S256
# only), public clients, refresh tokens replaced on every use. The remote MCP
# server passes the access token on to this API, which reads it like an API key.
module AgentOAuth
  # An error the OAuth client is told about, by its RFC 6749 name.
  class Error < StandardError
    attr_reader :code, :status

    def initialize(code, message, status: :bad_request)
      super(message)
      @code = code
      @status = status
    end
  end

  Tokens = Struct.new(:access_token, :refresh_token, :expires_in)

  module_function

  def client!(client_id)
    client = AgentOAuthClient.find_by(id: client_id) if client_id.to_s.match?(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
    client || raise(Error.new("invalid_client", "Unknown client."))
  end

  # Checked before anyone is sent to redirect_uri: a request that fails here
  # must be shown to the person and never redirected.
  def validate_request!(client_id:, redirect_uri:, code_challenge:, code_challenge_method:, response_type: "code")
    client = client!(client_id)
    raise Error.new("invalid_request", "This redirect address is not registered for the app.") unless client.redirect_uri_registered?(redirect_uri)
    raise Error.new("unsupported_response_type", "Only the code response type is supported.") unless response_type == "code"
    unless code_challenge_method == "S256" && code_challenge.to_s.match?(/\A[A-Za-z0-9\-._~]{43,128}\z/)
      raise Error.new("invalid_request", "A PKCE S256 code challenge is required.")
    end

    client
  end

  # The person consented. Returns the address to send them back to. It names
  # the issuer (RFC 9207), so a client that talks to several servers can tell
  # whose answer this is.
  def approve!(user:, client:, redirect_uri:, code_challenge:, issuer:, state: nil, resource: nil)
    raw = SecureRandom.urlsafe_base64(32)
    client.agent_oauth_codes.create!(
      user: user, code_digest: AgentOAuthToken.digest(raw), redirect_uri: redirect_uri,
      code_challenge: code_challenge, resource: resource.presence, expires_at: AgentOAuthCode::LIFETIME.from_now
    )
    redirect_with(redirect_uri, code: raw, state: state, iss: issuer)
  end

  # The person refused.
  def denial(redirect_uri:, issuer:, state: nil)
    redirect_with(redirect_uri, error: "access_denied", state: state, iss: issuer)
  end

  def exchange_code!(client_id:, code:, redirect_uri:, code_verifier:)
    client = client!(client_id)
    grant = client.agent_oauth_codes.find_by(code_digest: AgentOAuthToken.digest(code))
    raise Error.new("invalid_grant", "The code is not valid.") unless grant

    tokens = grant.with_lock do
      # Left to the caller below: an error raised here would roll the revocation back.
      next :reused if grant.used_at
      raise Error.new("invalid_grant", "The code has expired.") if grant.expired?
      raise Error.new("invalid_grant", "The redirect address does not match.") unless grant.redirect_uri == redirect_uri
      raise Error.new("invalid_grant", "The code verifier does not match.") unless verifier_matches?(grant, code_verifier)
      raise Error.new("invalid_grant", "The account is suspended.") if grant.user.disabled_at.present?

      grant.update!(used_at: Time.current)
      issue(client: client, user: grant.user, grant_id: grant.id, resource: grant.resource)
    end
    return tokens unless tokens == :reused

    # A code seen twice may have been stolen: end what the first use got.
    revoke_grant(grant.id)
    raise Error.new("invalid_grant", "The code has already been used.")
  end

  def refresh!(client_id:, refresh_token:)
    client = client!(client_id)
    current = client.agent_oauth_tokens.find_by(refresh_token_digest: AgentOAuthToken.digest(refresh_token))
    raise Error.new("invalid_grant", "The refresh token is not valid.") unless current

    tokens = current.with_lock do
      next :reused if current.revoked_at
      raise Error.new("invalid_grant", "The refresh token has expired.") if current.refresh_expires_at <= Time.current
      raise Error.new("invalid_grant", "The account is suspended.") if current.user.disabled_at.present?

      current.update!(revoked_at: Time.current)
      issue(client: client, user: current.user, grant_id: current.grant_id, resource: current.resource)
    end
    return tokens unless tokens == :reused

    # A replaced refresh token came back: someone else may hold the new one.
    revoke_grant(current.grant_id)
    raise Error.new("invalid_grant", "The refresh token has been used or revoked.")
  end

  # RFC 7009: either kind of token ends the whole connection, and an unknown
  # token is not an error.
  def revoke(token)
    digest = AgentOAuthToken.digest(token)
    found = AgentOAuthToken.find_by(access_token_digest: digest) || AgentOAuthToken.find_by(refresh_token_digest: digest)
    revoke_grant(found.grant_id) if found
  end

  def revoke_grant(grant_id)
    AgentOAuthToken.where(grant_id: grant_id, revoked_at: nil).update_all(revoked_at: Time.current)
  end

  def issue(client:, user:, grant_id:, resource:)
    access = "#{AgentOAuthToken::ACCESS_PREFIX}#{SecureRandom.hex(32)}"
    refresh = "#{AgentOAuthToken::REFRESH_PREFIX}#{SecureRandom.hex(32)}"
    client.agent_oauth_tokens.create!(
      user: user, grant_id: grant_id, resource: resource,
      access_token_digest: AgentOAuthToken.digest(access), refresh_token_digest: AgentOAuthToken.digest(refresh),
      expires_at: AgentOAuthToken::ACCESS_LIFETIME.from_now, refresh_expires_at: AgentOAuthToken::REFRESH_LIFETIME.from_now
    )
    Tokens.new(access, refresh, AgentOAuthToken::ACCESS_LIFETIME.to_i)
  end

  def verifier_matches?(grant, verifier)
    return false unless verifier.to_s.match?(/\A[A-Za-z0-9\-._~]{43,128}\z/)

    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    ActiveSupport::SecurityUtils.secure_compare(challenge, grant.code_challenge)
  end

  def redirect_with(redirect_uri, **params)
    uri = URI.parse(redirect_uri)
    query = URI.decode_www_form(uri.query.to_s) + params.compact.map { |key, value| [key.to_s, value.to_s] }
    uri.query = URI.encode_www_form(query)
    uri.to_s
  end

  # Where this API is served from: the OAuth issuer.
  def issuer(request)
    ENV.fetch("API_PUBLIC_URL", request.base_url).chomp("/")
  end

  def frontend_url
    ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com").chomp("/")
  end
end
