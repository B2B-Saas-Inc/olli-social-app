# frozen_string_literal: true

module Slack
  class ApiClient
    BASE_URL = "https://slack.com/api"

    def initialize(integration)
      @integration = integration
      @token = integration.access_token
    end

    def get(method_name, params: {})
      response = connection.get(method_name) do |req|
        req.params = params
      end

      data = JSON.parse(response.body)
      raise SlackApiError, "Slack API error: #{data["error"]}" unless data["ok"]

      data
    end

    def post(method_name, body: {})
      response = connection.post(method_name) do |req|
        req.body = body.to_json
      end

      data = JSON.parse(response.body)
      raise SlackApiError, "Slack API error: #{data["error"]}" unless data["ok"]

      data
    end

    class SlackApiError < StandardError; end

    private

    def connection
      @connection ||= Faraday.new(url: BASE_URL) do |conn|
        conn.request :json
        conn.headers["Authorization"] = "Bearer #{@token}"
        conn.headers["Content-Type"] = "application/json; charset=utf-8"
        conn.adapter Faraday.default_adapter
      end
    end
  end
end
