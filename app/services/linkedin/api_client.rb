# frozen_string_literal: true

module Linkedin
  # HTTP client for the LinkedIn REST API.
  #
  # Wraps all requests in a circuit breaker (MEDIUM-10) and configures
  # explicit timeouts to prevent thread-pool exhaustion during API outages.
  class ApiClient
    BASE_URL = "https://api.linkedin.com"

    # Default timeouts (seconds).
    CONNECT_TIMEOUT = 5
    READ_TIMEOUT    = 10

    def initialize(integration)
      @integration = integration
    end

    # Perform a GET request to the LinkedIn API.
    #
    # @param path [String] API path (e.g. "/v2/me")
    # @param params [Hash] query parameters
    # @param headers [Hash] additional headers
    # @return [Hash] parsed JSON response
    def get(path, params: {}, headers: {})
      request(:get, path, params: params, headers: headers)
    end

    # Perform a POST request to the LinkedIn API.
    #
    # @param path [String] API path
    # @param body [Hash] request body (serialised to JSON)
    # @param headers [Hash] additional headers
    # @return [Hash] parsed JSON response
    def post(path, body: {}, headers: {})
      request(:post, path, body: body, headers: headers)
    end

    # Perform a DELETE request to the LinkedIn API.
    #
    # @param path [String] API path
    # @param headers [Hash] additional headers
    # @return [Hash] parsed JSON response
    def delete(path, headers: {})
      request(:delete, path, headers: headers)
    end

    private

    # Execute an HTTP request through the LinkedIn circuit breaker.
    #
    # The circuit breaker tracks consecutive failures and opens after 5,
    # rejecting subsequent calls for 60 seconds. This prevents a LinkedIn
    # outage from blocking all Puma threads.
    #
    # @raise [CircuitBreaker::CircuitOpenError] when the circuit is open
    # @raise [Faraday::TimeoutError] on request timeout
    def request(method, path, params: {}, body: {}, headers: {})
      ensure_valid_token!

      circuit_breaker.call do
        response = connection.public_send(method, path) do |req|
          req.params = params if params.any?
          req.body = body.to_json if body.any? && method != :get
          req.headers.merge!(headers) if headers.any?
        end

        parse(response)
      end
    rescue Faraday::UnauthorizedError
      refresh_and_retry!(method, path, params: params, body: body, headers: headers)
    end

    # Creating a post answers 201 with no body; its id is in a header.
    def parse(response)
      data = response.body.present? ? JSON.parse(response.body) : {}
      id = response.headers["x-restli-id"]
      data["id"] ||= id if id.present?
      data
    end

    # Retry after refreshing the OAuth token.
    def refresh_and_retry!(method, path, params: {}, body: {}, headers: {})
      Linkedin::OAuthService.new.refresh_token(@integration)
      @connection = nil

      circuit_breaker.call do
        response = connection.public_send(method, path) do |req|
          req.params = params if params.any?
          req.body = body.to_json if body.any? && method != :get
          req.headers.merge!(headers) if headers.any?
        end

        parse(response)
      end
    end

    # Refresh the OAuth token if it is about to expire.
    def ensure_valid_token!
      return unless @integration.token_expires_soon?

      Linkedin::OAuthService.new.refresh_token(@integration)
      @integration.reload
      @connection = nil
    end

    # Build or return the cached Faraday connection with explicit timeouts.
    def connection
      @connection ||= Faraday.new(url: BASE_URL) do |conn|
        conn.request :json
        conn.response :raise_error
        conn.headers["Authorization"] = "Bearer #{@integration.access_token}"
        conn.headers["Content-Type"] = "application/json"
        conn.headers["X-Restli-Protocol-Version"] = "2.0.0"
        conn.headers["LinkedIn-Version"] = "202603"
        conn.options.timeout = READ_TIMEOUT
        conn.options.open_timeout = CONNECT_TIMEOUT
        conn.adapter Faraday.default_adapter
      end
    end

    # Look up the LinkedIn circuit breaker instance.
    def circuit_breaker
      Rails.application.config.circuit_breakers[:linkedin]
    end
  end
end
