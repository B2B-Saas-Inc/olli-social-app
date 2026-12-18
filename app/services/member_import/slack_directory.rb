# frozen_string_literal: true

module MemberImport
  # The people in the workspace's connected Slack team, read with users.list.
  # The Slack app already has users:read and users:read.email for
  # notifications, so no new grant is asked for.
  # https://api.slack.com/methods/users.list
  class SlackDirectory
    PAGE_SIZE = 200
    SLACKBOT = "USLACKBOT"

    def initialize(integration)
      @integration = integration
    end

    def call
      tally = Directory::Tally.new
      cursor = nil

      loop do
        page = client.get("users.list", params: { limit: PAGE_SIZE, cursor: cursor }.compact)
        page.fetch("members", []).each do |member|
          return tally.result("slack", truncated: true) if tally.full?

          add(tally, member)
        end
        cursor = page.dig("response_metadata", "next_cursor").presence
        break unless cursor
      end

      tally.result("slack")
    rescue Slack::ApiClient::SlackApiError, Faraday::Error, JSON::ParserError, KeyError => e
      Rails.logger.warn("[MemberImport::SlackDirectory] #{e.class}: #{e.message}")
      raise Directory::Error, "Slack didn't return its member list. Try again, or reconnect Slack in Settings."
    end

    private

    # Guests (single- and multi-channel) belong to other organizations, so
    # they are left out with bots, apps and deactivated accounts.
    def add(tally, member)
      reason = if member["deleted"] then "deactivated"
               elsif member["is_bot"] || member["is_app_user"] || member["id"] == SLACKBOT then "bot"
               elsif member["is_restricted"] || member["is_ultra_restricted"] then "guest"
               end
      return tally.skip(reason) if reason

      profile = member.fetch("profile", {})
      tally.add(email: profile["email"],
                name: profile["real_name"].presence || member["real_name"].presence || profile["display_name"],
                photo_url: profile["image_72"])
    end

    def client
      @client ||= Slack::ApiClient.new(@integration)
    end
  end
end
