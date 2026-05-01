# frozen_string_literal: true

module Slack
  class EventService
    def initialize; end

    def process(payload)
      event_type = payload.dig("event", "type")
      team_id = payload["team_id"]

      Rails.logger.info("[SlackEvent] Processing event: #{event_type} for team: #{team_id}")

      case event_type
      when "message"
        handle_message_event(payload)
      when "app_mention"
        handle_app_mention(payload)
      when "member_joined_channel"
        handle_member_joined(payload)
      when "channel_created"
        handle_channel_created(payload)
      when "app_home_opened"
        handle_app_home_opened(payload)
      else
        Rails.logger.info("[SlackEvent] Unhandled event type: #{event_type}")
      end
    end

    private

    def handle_message_event(payload)
      event = payload["event"]
      team_id = payload["team_id"]

      # Skip bot messages to prevent loops
      return if event["bot_id"].present? || event["subtype"] == "bot_message"

      integration = find_integration(team_id)
      return unless integration

      channel_id = event["channel"]
      user_id = event["user"]
      text = event["text"]
      ts = event["ts"]

      Rails.logger.info("[SlackEvent] Message from #{user_id} in #{channel_id}: #{text&.truncate(50)}")

      # Check if the message mentions the bot
      bot_user_id = integration.platform_settings&.dig("bot_user_id")
      return unless bot_user_id && text&.include?("<@#{bot_user_id}>")

      handle_bot_mention(integration, channel_id, user_id, text, ts)
    end

    def handle_app_mention(payload)
      event = payload["event"]
      team_id = payload["team_id"]

      integration = find_integration(team_id)
      return unless integration

      channel_id = event["channel"]
      user_id = event["user"]
      text = event["text"]
      ts = event["ts"]

      handle_bot_mention(integration, channel_id, user_id, text, ts)
    end

    def handle_bot_mention(integration, channel_id, user_id, _text, ts)
      client = ApiClient.new(integration)

      client.post("chat.postMessage", body: {
                    channel: channel_id,
                    text: "Hey <@#{user_id}>! I'm olli, your social media assistant. Use `/olli help` to see what I can do!",
                    thread_ts: ts
                  })
    rescue ApiClient::SlackApiError => e
      Rails.logger.error("[SlackEvent] Error responding to mention: #{e.message}")
    end

    def handle_member_joined(payload)
      Rails.logger.info("[SlackEvent] Member joined channel: #{payload.dig("event", "channel")}")
    end

    def handle_channel_created(payload)
      Rails.logger.info("[SlackEvent] Channel created: #{payload.dig("event", "channel", "name")}")
    end

    def handle_app_home_opened(payload)
      event = payload["event"]
      team_id = payload["team_id"]

      integration = find_integration(team_id)
      return unless integration

      publish_home_tab(integration, event["user"])
    end

    def publish_home_tab(integration, slack_user_id)
      client = ApiClient.new(integration)

      blocks = [
        {
          type: "section",
          text: {
            type: "mrkdwn",
            text: "*Welcome to olli!*\nYour social media management assistant."
          }
        },
        { type: "divider" },
        {
          type: "section",
          text: {
            type: "mrkdwn",
            text: "Use `/olli` commands to manage your social media content directly from Slack.\n\n*Available Commands:*\n- `/olli help` - Show help\n- `/olli schedule` - Schedule a post\n- `/olli drafts` - View your drafts\n- `/olli campaigns` - View active campaigns"
          }
        }
      ]

      client.post("views.publish", body: {
                    user_id: slack_user_id,
                    view: {
                      type: "home",
                      blocks: blocks
                    }
                  })
    rescue ApiClient::SlackApiError => e
      Rails.logger.error("[SlackEvent] Error publishing home tab: #{e.message}")
    end

    def find_integration(team_id)
      Integration.where(platform: "slack", status: :active)
                 .find { |i| i.platform_settings&.dig("team_id") == team_id }
    end
  end
end
