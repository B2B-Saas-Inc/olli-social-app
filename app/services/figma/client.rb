# frozen_string_literal: true

module Figma
  # The few Figma REST calls an import makes, as the person who connected.
  # Figma counts file reads against that person's seat and the file's plan
  # (developers.figma.com/docs/rest-api/rate-limits), so an import makes as few
  # as it can: one read of the frame, one request for every picture.
  class Client
    BASE_URL = "https://api.figma.com"

    def initialize(connection)
      @connection = connection
    end

    # { "id" => ..., "handle" => ... }
    def me
      get("/v1/me")
    end

    # The frame's node, with everything in it, or nil when the file has no such node.
    def node(file_key, node_id)
      get("/v1/files/#{file_key}/nodes", ids: node_id).dig("nodes", node_id, "document")
    end

    # Node id => the address of a PNG of that node (nil where Figma drew nothing).
    def renders(file_key, node_ids, scale:)
      return {} if node_ids.empty?

      get("/v1/images/#{file_key}", ids: node_ids.join(","), format: "png", scale: scale.round(2)).fetch("images", {}) || {}
    end

    # Image ref => the address of a picture placed in the file.
    def image_fills(file_key)
      get("/v1/files/#{file_key}/images").dig("meta", "images") || {}
    end

    private

    def get(path, params = {})
      response = http.get(path, params) { |request| request.headers["Authorization"] = "Bearer #{access_token}" }
      return JSON.parse(response.body) if response.success?

      raise Error, failure(response)
    rescue JSON::ParserError
      raise Error, "Figma sent a reply Olli could not read. Try again in a minute."
    end

    def failure(response)
      case response.status
      when 403 then "Figma would not open this file for your account. Check that you can open it in Figma, or connect Figma again."
      when 404 then "Figma could not find that file. Check the link."
      when 429 then rate_limited(response.headers["retry-after"].to_i)
      when 400 then "Figma could not read that frame. Copy the link to the frame again."
      else "Figma could not be reached just now. Try again in a minute."
      end
    end

    def rate_limited(seconds)
      wait = if seconds > 3600 then "in about #{(seconds / 3600.0).ceil} hours"
             elsif seconds > 90 then "in about #{(seconds / 60.0).ceil} minutes"
             else "in a minute"
             end
      "Figma is limiting how often your account can read this file. Try again #{wait}. " \
        "Viewer seats and files on Figma's free plan get very few reads."
    end

    # The stored token, renewed first when it is about to run out.
    def access_token
      renew if @connection.token_expires_soon? && @connection.refresh_token.present?
      @connection.access_token.presence || raise(Error, "Connect your Figma account again.")
    end

    def renew
      fresh = OAuthService.new.refresh(@connection.refresh_token)
      @connection.update!(access_token: fresh[:access_token], token_expires_at: fresh[:expires_at])
    rescue Error
      raise Error, "Your Figma sign-in has expired. Connect Figma again."
    end

    def http
      @http ||= Faraday.new(url: BASE_URL) do |conn|
        conn.options.timeout = 45
        conn.options.open_timeout = 5
        conn.adapter Faraday.default_adapter
      end
    end
  end
end
