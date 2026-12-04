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

    def request(method, path, params: {}, body: {})
      ensure_valid_token!

      response = connection.public_send(method, path) do |req|
        req.params = params if params.any?
        req.body = body.to_json if body.any? && method != :get
      end

      JSON.parse(response.body)
    rescue Faraday::UnauthorizedError
      refresh_and_retry!(method, path, params: params, body: body)
    end

    def refresh_and_retry!(method, path, params: {}, body: {})
      refresh_token!(force: true)

      response = connection.public_send(method, path) do |req|
        req.params = params if params.any?
        req.body = body.to_json if body.any? && method != :get
      end

      JSON.parse(response.body)
    end

    def ensure_valid_token!
      refresh_token!(force: false) if @integration.token_expires_soon?
    end

    # X rotates refresh tokens, so two jobs refreshing at once would revoke the
    # connection. The row lock lets only the first one refresh.
    def refresh_token!(force:)
      stale = @integration.access_token

      Integration.transaction do
        current = Integration.lock.find(@integration.id)
        ::Twitter::OAuthService.new.refresh_token(current) if current.access_token == stale && (force || current.token_expires_soon?)
        @integration = current
      end
      @connection = nil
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
