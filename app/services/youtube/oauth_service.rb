# frozen_string_literal: true

module Youtube
  class OAuthService
    TOKEN = "https://oauth2.googleapis.com/token"
    API = "https://www.googleapis.com/youtube/v3"
    SCOPES = %w[youtube.upload youtube.readonly].map { |s| "https://www.googleapis.com/auth/#{s}" }.freeze
    ERROR = "Reconnect the approved YouTube channel."

    def self.approved?(workspace_id, channel, key = "YOUTUBE_PUBLISH_ACCOUNTS")
      channel.present? && ENV.fetch(key, "").split(",").include?("#{workspace_id}:#{channel}")
    end

    def self.visibilities(account)
      approved?(account.workspace_id, account.external_id, "YOUTUBE_VERIFIED_VISIBILITY_ACCOUNTS") ? %w[private unlisted public] : ["private"]
    end

    def self.authorize(state)
      params = { client_id: ENV.fetch("YOUTUBE_CLIENT_ID"), redirect_uri: ENV.fetch("YOUTUBE_REDIRECT_URI"), scope: SCOPES.join(" "),
                 response_type: "code", access_type: "offline", prompt: "consent", state: state }
      "https://accounts.google.com/o/oauth2/v2/auth?#{params.to_query}"
    end

    def self.tokens(params)
      Social::Http.post(TOKEN, params.merge(client_id: ENV.fetch("YOUTUBE_CLIENT_ID"), client_secret: ENV.fetch("YOUTUBE_CLIENT_SECRET")))
    rescue Faraday::Error, JSON::ParserError
      raise Social::PublishError, ERROR, cause: nil
    end

    def self.channel(token)
      response = Social::Http.connection(headers: { "Authorization" => "Bearer #{token}" }).get("#{API}/channels", mine: true, part: "snippet")
      items = Social::Http.parse(response).fetch("items")
      raise Social::PublishError, "Choose one YouTube channel and reconnect." unless items.one?

      items.first
    rescue Faraday::Error, KeyError, JSON::ParserError
      raise Social::PublishError, ERROR, cause: nil
    end

    def self.access_token(integration)
      integration.with_lock do
        raise Social::PublishError, ERROR unless integration.status_active?

        if integration.token_expires_soon?
          tokens = tokens(grant_type: "refresh_token", refresh_token: integration.refresh_token)
          integration.update!(access_token: tokens.fetch("access_token"), token_expires_at: Integer(tokens.fetch("expires_in")).seconds.from_now)
        end
        integration.access_token
      end
    end
  end
end
