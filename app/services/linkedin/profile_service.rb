# frozen_string_literal: true

module Linkedin
  class ProfileService
    PROFILE_ENDPOINT = "/v2/me"
    PROFILE_FIELDS = "id,firstName,lastName,profilePicture(displayImage~:playableStreams),headline"

    def initialize(access_token_or_integration)
      if access_token_or_integration.is_a?(Integration)
        @client = ApiClient.new(access_token_or_integration)
        @direct_token = nil
      else
        @client = nil
        @direct_token = access_token_or_integration
      end
    end

    def fetch_profile
      profile_data = fetch_profile_data

      {
        id: profile_data["id"],
        first_name: extract_localized_name(profile_data, "firstName"),
        last_name: extract_localized_name(profile_data, "lastName"),
        display_name: "#{extract_localized_name(profile_data, "firstName")} #{extract_localized_name(profile_data, "lastName")}".strip,
        email: nil,
        profile_picture_url: extract_profile_picture(profile_data)
      }
    end

    private

    def fetch_profile_data
      if @client
        @client.get(PROFILE_ENDPOINT, params: { projection: "(#{PROFILE_FIELDS})" })
      else
        direct_get(PROFILE_ENDPOINT, projection: "(#{PROFILE_FIELDS})")
      end
    end

    def direct_get(path, **params)
      response = direct_connection.get(path) do |req|
        req.params = params
      end
      JSON.parse(response.body)
    end

    def direct_connection
      @direct_connection ||= Faraday.new(url: "https://api.linkedin.com") do |conn|
        conn.response :raise_error
        conn.headers["Authorization"] = "Bearer #{@direct_token}"
        conn.headers["Content-Type"] = "application/json"
        conn.adapter Faraday.default_adapter
      end
    end

    def extract_localized_name(data, field)
      locale_data = data.dig(field, "localized")
      return "" unless locale_data

      locale_data.values.first || ""
    end

    def extract_profile_picture(data)
      elements = data.dig("profilePicture", "displayImage~", "elements") || []
      largest = elements.max_by { |e| e.dig("data", "com.linkedin.digitalmedia.mediaartifact.StillImage", "displaySize", "width") || 0 }
      largest&.dig("identifiers", 0, "identifier")
    end
  end
end
