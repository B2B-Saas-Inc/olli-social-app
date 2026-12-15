# frozen_string_literal: true

module Twitter
  class ApiClient
    BASE_URL = "https://api.x.com/2/"

    def initialize(integration)
      @integration = integration
    end

    def get(path, params: {})
      request(:get, path, params: params)
    end

    def post(path, body: {})
      request(:post, path, body: body)
    end

    def delete(path)
      request(:delete, path)
    end

    private

    # Refreshes the token first when it is due, and once more if X refuses it.
    #
    # @raise [Twitter::ReconnectRequiredError] when only a new sign-in will help
    # @raise [Social::XAccess::PlanRequiredError] when the workspace's plan leaves X out
    def request(method, path, params: {}, body: {})
      # X bills every call, so nothing reaches it for a plan without X.
      ::Social::XAccess.check!(@integration.workspace)
      ensure_valid_token!

      send_refreshing_once(method, path, params: params, body: body)
    end

    # Apart from #request so that a 401 from the refresh above is not taken for
    # a refused API call and refreshed a second time.
    def send_refreshing_once(method, path, **)
      perform(method, path, **)
    rescue Faraday::UnauthorizedError
      refresh_token!(force: true)
      perform(method, path, **)
    end

    def perform(method, path, params:, body:)
      response = connection.public_send(method, path) do |req|
        req.params = params if params.any?
        req.body = body.to_json if body.any? && method != :get
      end

      JSON.parse(response.body)
    end

    def ensure_valid_token!
      # Marked earlier: X has already said no.
      raise ReconnectRequiredError if @integration.status_error?
      return unless @integration.token_expires_soon?
      # With nothing to refresh with, use what is left of the access token.
      return if @integration.refresh_token.blank? && !@integration.token_expired?

      refresh_token!(force: false)
    end

    # X rotates refresh tokens, so two jobs refreshing at once would revoke the
    # connection. The row lock lets only the first one refresh.
    def refresh_token!(force:)
      stale = @integration.access_token
      credentials = nil

      Integration.transaction do
        current = Integration.lock.find(@integration.id)
        # Marked while this call waited for the lock.
        raise ReconnectRequiredError if current.status_error?

        credentials = [current.access_token, current.refresh_token]
        ::Twitter::OAuthService.new.refresh_token(current) if current.access_token == stale && (force || current.token_expires_soon?)
        @integration = current
      end
      @connection = nil
    rescue ReconnectRequiredError => e
      require_reconnect!(e, credentials)
    end

    # Only once the lock's transaction is over: raising inside it would roll the
    # mark back. credentials is nil when the connection was already marked.
    def require_reconnect!(error, credentials)
      raise error if credentials.nil? || ::Social::RequireReconnect.call(@integration, credentials: credentials)

      # Reconnected or removed in the meantime: only this attempt failed.
      raise error.cause || error
    end

    def connection
      @connection ||= Faraday.new(url: BASE_URL) do |conn|
        conn.request :json
        conn.response :raise_error
        conn.headers["Authorization"] = "Bearer #{@integration.access_token}"
        conn.headers["Content-Type"] = "application/json"
        conn.options.open_timeout = 5
        conn.options.timeout = 30
        conn.adapter Faraday.default_adapter
      end
    end
  end
end
