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

      team = Team.find(team_id)
      return unless team

      channel_id = event["channel"]
      user_id = event["user"]
      text = event["text"]
      ts = event["ts"]

      Rails.logger.info("[SlackEvent] Message from #{user_id} in #{channel_id}: #{text&.truncate(50)}")

      # Check if the message mentions the bot, which is the same bot for every
      # connection to the team
      bot_user_id = team.connections.first.integration.platform_settings&.dig("bot_user_id")
      return unless bot_user_id && text&.include?("<@#{bot_user_id}>")

      handle_bot_mention(team, channel_id, user_id, ts)
    end

    def handle_app_mention(payload)
      event = payload["event"]
      team_id = payload["team_id"]

      team = Team.find(team_id)
      return unless team

      handle_bot_mention(team, event["channel"], event["user"], event["ts"])
    end

    def handle_bot_mention(team, channel_id, user_id, ts)
      connection = team.destination(channel_id)
      next_step = if connection
                    "Use `/olli help` to see what I can do!"
                  else
                    "Run `/olli workspace` to link this channel to an olli workspace."
                  end
      client = ApiClient.new((connection || team.connections.first).integration)

      client.post("chat.postMessage", body: {
                    channel: channel_id,
                    text: "Hey <@#{user_id}>! I'm olli, your social media assistant. #{next_step}",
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

      team = Team.find(team_id)
      return unless team

      # The home tab shows nothing of any one workspace
      publish_home_tab(team.connections.first.integration, event["user"])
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
            text: "Use `/olli` commands to manage your social media content directly from Slack.\n\n*Available Commands:*\n- `/olli help` - Show help\n- `/olli schedule` - Schedule a post\n- `/olli drafts` - View your drafts\n- `/olli campaigns` - View active campaigns\n- `/olli workspace` - Link a channel to a workspace"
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
  end
end
