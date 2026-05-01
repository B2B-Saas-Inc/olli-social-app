# frozen_string_literal: true

module Twitter
  class ApiClient
    BASE_URL = "https://api.twitter.com/2"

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
      ::Twitter::OAuthService.new.refresh_token(@integration)
      @connection = nil

      response = connection.public_send(method, path) do |req|
        req.params = params if params.any?
        req.body = body.to_json if body.any? && method != :get
      end

      JSON.parse(response.body)
    end

    def ensure_valid_token!
      return unless @integration.token_expires_soon?

      ::Twitter::OAuthService.new.refresh_token(@integration)
      @integration.reload
      @connection = nil
    end

    def connection
      @connection ||= Faraday.new(url: BASE_URL) do |conn|
        conn.request :json
        conn.response :raise_error
        conn.headers["Authorization"] = "Bearer #{@integration.access_token}"
        conn.headers["Content-Type"] = "application/json"
        conn.adapter Faraday.default_adapter
      end
    end
  end
end
