# frozen_string_literal: true

module Social
  module Http
    OPEN_TIMEOUT = 5
    TIMEOUT = 30

    def self.connection(headers: {}, timeout: TIMEOUT)
      Faraday.new do |conn|
        conn.request :url_encoded
        conn.response :raise_error
        conn.headers.merge!(headers)
        conn.options.open_timeout = OPEN_TIMEOUT
        conn.options.timeout = timeout.to_i
        conn.adapter Faraday.default_adapter
      end
    end

    def self.get(url, params = {})
      parse(connection.get(url, params))
    end

    def self.post(url, params = {})
      parse(connection.post(url, params))
    end

    # For a request the network answers only after doing slow work.
    def self.post_and_wait(url, params, timeout:)
      parse(connection(timeout: timeout).post(url, params))
    end

    def self.parse(response)
      response.body.present? ? JSON.parse(response.body) : {}
    end
  end
end
