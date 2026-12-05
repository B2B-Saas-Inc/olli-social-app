# frozen_string_literal: true

module Linkedin
  # HTTP client for the LinkedIn REST API.
  #
  # Wraps all requests in a circuit breaker (MEDIUM-10) and configures
  # explicit timeouts to prevent thread-pool exhaustion during API outages.
  class ApiClient
    BASE_URL = "https://api.linkedin.com"

    # LinkedIn retires a version about a year after publishing it. 202611 stops
    # working on November 16, 2027.
    API_VERSION = "202611"

    # Default timeouts (seconds).
    CONNECT_TIMEOUT = 5
    READ_TIMEOUT    = 10

    # Writes query values into the URL exactly as given. LinkedIn's Rest.li 2.0
    # syntax reads "(", ")" and ":" as structure, so they must not be escaped;
    # the caller escapes whatever inside a value is data.
    module RestliParamsEncoder
      def self.encode(params)
        params.map { |key, value| "#{key}=#{value}" }.join("&")
      end

      def self.decode(query)
        Faraday::FlatParamsEncoder.decode(query)
      end
    end

    def initialize(integration)
      @integration = integration
    end

    # Perform a GET request to the LinkedIn API.
    #
    # @param path [String] API path (e.g. "/v2/me")
    # @param params [Hash] query parameters
    # @param headers [Hash] additional headers
    # @param restli [Boolean] send the params unescaped; see RestliParamsEncoder
    # @return [Hash] parsed JSON response
    def get(path, params: {}, headers: {}, restli: false)
      request(:get, path, params: params, headers: headers, restli: restli)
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

    # Refreshes the token first when it is due, and once more if LinkedIn
    # refuses it.
    #
    # @raise [Linkedin::ReconnectRequiredError] when only a new sign-in will help
    def request(method, path, params: {}, body: {}, headers: {}, restli: false)
      ensure_valid_token!

      send_refreshing_once(method, path, params: params, body: body, headers: headers, restli: restli)
    end

    # Apart from #request so that a 401 from the refresh above is not taken for
    # a refused API call and refreshed a second time.
    def send_refreshing_once(method, path, **)
      perform(method, path, **)
    rescue Faraday::UnauthorizedError
      refresh_and_retry!(method, path, **)
    end

    # Execute an HTTP request through the LinkedIn circuit breaker.
    #
    # The circuit breaker tracks consecutive failures and opens after 5,
    # rejecting subsequent calls for 60 seconds. This prevents a LinkedIn
    # outage from blocking all Puma threads.
    #
    # @raise [CircuitBreaker::CircuitOpenError] when the circuit is open
    # @raise [Faraday::TimeoutError] on request timeout
    def perform(method, path, params:, body:, headers:, restli:)
      circuit_breaker.call do
        response = connection.public_send(method, path) do |req|
          req.options.params_encoder = RestliParamsEncoder if restli
          req.params = params if params.any?
          req.body = body.to_json if body.any? && method != :get
          req.headers.merge!(headers) if headers.any?
        end

        parse(response)
      end
    end

    # Creating a post answers 201 with no body; its id is in a header.
    def parse(response)
      data = response.body.present? ? JSON.parse(response.body) : {}
      id = response.headers["x-restli-id"]
      data["id"] ||= id if id.present?
      data
    end

    # Retry after refreshing the OAuth token.
    def refresh_and_retry!(method, path, **)
      Linkedin::OAuthService.new.refresh_token(@integration)
      @connection = nil

      perform(method, path, **)
    end

    # Refresh the OAuth token if it is about to expire.
    def ensure_valid_token!
      # Marked earlier, possibly by this same job: LinkedIn has already said no.
      raise ReconnectRequiredError if @integration.status_error?
      return unless @integration.token_expires_soon?
      # With nothing to refresh with, use what is left of the access token.
      return if @integration.refresh_token.blank? && !@integration.token_expired?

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
        conn.headers["LinkedIn-Version"] = API_VERSION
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
