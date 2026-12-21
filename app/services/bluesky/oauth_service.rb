# frozen_string_literal: true

module Bluesky
  # V1 accepts Bluesky-hosted PLC accounts only. Never connect to an arbitrary
  # URL supplied by a handle, DID document, callback or remote metadata.
  class OAuthService
    ISSUER = "https://bsky.social"
    # Publishing needs only the base scope. A connection made before likes and
    # reposts were asked for keeps working without them until it reconnects.
    BASE_SCOPE = "atproto repo:app.bsky.feed.post?action=create blob:image/*"
    # A video goes to Bluesky's video service with a service token the PDS issues,
    # which these two grants allow. A connection made before they were asked for
    # keeps publishing text and images, and is told to reconnect for video.
    VIDEO_SCOPE = "blob:video/mp4 rpc:com.atproto.repo.uploadBlob?aud=*"
    LIKE_SCOPE = "repo:app.bsky.feed.like?action=create"
    REPOST_SCOPE = "repo:app.bsky.feed.repost?action=create"
    SCOPE = [BASE_SCOPE, VIDEO_SCOPE, LIKE_SCOPE, REPOST_SCOPE].join(" ")
    DID = /\Adid:plc:[a-z2-7]{24}\z/
    PDS = %r{\Ahttps://(?:[a-z0-9-]+\.)+host\.bsky\.network\z}
    ERROR = "Bluesky could not confirm this connection. Reconnect this account."

    def self.metadata
      { client_id: ENV.fetch("BLUESKY_CLIENT_ID"), client_name: "Olli Social", application_type: "web",
        grant_types: %w[authorization_code refresh_token], response_types: ["code"], redirect_uris: [ENV.fetch("BLUESKY_REDIRECT_URI")],
        scope: "#{SCOPE} transition:chat.bsky", token_endpoint_auth_method: "none", dpop_bound_access_tokens: true }
    end

    def self.discover(did)
      raise Social::PublishError, ERROR unless DID.match?(did.to_s)

      doc = Social::Http.get("https://plc.directory/#{did}")
      service = Array(doc["service"]).find do |s|
        ["#atproto_pds", "#{did}#atproto_pds"].include?(s["id"]) && s["type"] == "AtprotoPersonalDataServer"
      end
      pds = service&.fetch("serviceEndpoint", nil).to_s
      raise Social::PublishError, ERROR unless doc["id"] == did && PDS.match?(pds)

      resource = Social::Http.get("#{pds}/.well-known/oauth-protected-resource")
      raise Social::PublishError, ERROR unless resource["resource"] == pds && resource["authorization_servers"] == [ISSUER]

      [pds, Array(doc["alsoKnownAs"]).grep(%r{\Aat://[a-z0-9.-]+\z}i).first.to_s.delete_prefix("at://").presence || did]
    end

    def self.encryptor
      ActiveSupport::MessageEncryptor.new(Rails.application.key_generator.generate_key("bluesky-pending-session", 32), cipher: "aes-256-gcm")
    end

    def self.digest(value)
      Base64.urlsafe_encode64(Digest::SHA256.digest(value), padding: false)
    end

    def initialize(pem = nil)
      @key = pem ? OpenSSL::PKey.read(pem) : OpenSSL::PKey::EC.generate("prime256v1")
      @nonces = {}
    end

    def private_pem
      @key.private_to_pem
    end

    def authorize(state, verifier, extra: [])
      config = Social::Http.get("#{ISSUER}/.well-known/oauth-authorization-server")
      expected = { "issuer" => ISSUER, "authorization_endpoint" => "#{ISSUER}/oauth/authorize", "token_endpoint" => "#{ISSUER}/oauth/token",
                   "pushed_authorization_request_endpoint" => "#{ISSUER}/oauth/par" }
      raise Social::PublishError, ERROR unless expected.all? { |k, v| config[k] == v }

      request = signed(:post, expected.fetch("pushed_authorization_request_endpoint"), body: {
                         client_id: ENV.fetch("BLUESKY_CLIENT_ID"), redirect_uri: ENV.fetch("BLUESKY_REDIRECT_URI"), response_type: "code",
                         scope: (SCOPE.split | extra).join(" "), state: state, code_challenge_method: "S256",
                         code_challenge: self.class.digest(verifier)
                       })
      query = { client_id: ENV.fetch("BLUESKY_CLIENT_ID"), request_uri: request.fetch("request_uri") }
      "#{expected.fetch("authorization_endpoint")}?#{query.to_query}"
    end

    def tokens(params)
      response = signed(:post, "#{ISSUER}/oauth/token", body: params.merge(client_id: ENV.fetch("BLUESKY_CLIENT_ID")))
      ok = response["token_type"].to_s.casecmp?("DPoP") && (BASE_SCOPE.split - response.fetch("scope", "").split).empty?
      raise Social::PublishError, ERROR unless ok

      response
    end

    def signed(method, url, token: nil, body: nil, type: nil, query: {}, chat: false)
      origin = URI(url).host
      2.times do |i|
        claims = { jti: SecureRandom.uuid, iat: Time.current.to_i, htm: method.to_s.upcase, htu: url, nonce: @nonces[origin] }.compact
        claims[:ath] = self.class.digest(token) if token
        proof = JWT.encode(claims, @key, "ES256", typ: "dpop+jwt", jwk: JWT::JWK.new(@key).export.except(:kid))
        headers = { "DPoP" => proof }
        headers["Authorization"] = "DPoP #{token}" if token
        headers["atproto-proxy"] = "did:web:api.bsky.chat#bsky_chat" if chat
        headers["Content-Type"] = type if type
        begin
          response = Social::Http.connection(headers: headers).run_request(method, url, body, {}) { |r| r.params.update(query) }
          @nonces[origin] = response.headers["dpop-nonce"] if response.headers["dpop-nonce"].present?
          return Social::Http.parse(response)
        rescue Faraday::ClientError => e
          reason = error_code(e.response_body)
          nonce = e.response_headers&.fetch("dpop-nonce", nil)
          return nil if method == :get && reason == "RecordNotFound"
          raise Social::PublishError, ERROR unless i.zero? && nonce.present? && reason.to_s.casecmp?("use_dpop_nonce")

          @nonces[origin] = nonce
        end
      end
    rescue Faraday::Error, JSON::ParserError
      raise Social::PublishError, ERROR, cause: nil
    end

    private

    def error_code(body)
      JSON.parse(body.to_s)["error"]
    rescue JSON::ParserError
      nil
    end
  end
end
