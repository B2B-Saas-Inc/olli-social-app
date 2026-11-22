# frozen_string_literal: true

class SlackNotificationJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  def perform(user_id, notification_id, workspace_id)
    user = User.find(user_id)
    notification = Notification.find(notification_id)
    workspace = Workspace.find(workspace_id)

    # Find user's personal Slack integration
    slack_integration = workspace.integrations.find_by(
      platform: "slack",
      status: :active
    )

    return unless slack_integration

    # Build Slack message payload
    message = build_slack_message(notification)

    # Send via Slack API
    send_slack_dm(
      token: slack_integration.decrypted_access_token,
      user_slack_id: find_user_slack_id(user, slack_integration),
      message: message
    )
  rescue ActiveRecord::RecordNotFound => e
    Rails.logger.warn("[SlackNotificationJob] Record not found: #{e.message}")
  end

  private

  def build_slack_message(notification)
    {
      text: notification.title,
      blocks: [
        {
          type: "section",
          text: {
            type: "mrkdwn",
            text: "*#{notification.title}*\n#{notification.body}"
          }
        },
        if notification.link
          {
            type: "actions",
            elements: [
              {
                type: "button",
                text: { type: "plain_text", text: "View in Olli" },
                url: "#{ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")}#{notification.link}",
                action_id: "view_notification"
              }
            ]
          }
        end
      ].compact
    }
  end

  def send_slack_dm(token:, user_slack_id:, message:)
    return unless user_slack_id

    conn = Faraday.new(url: "https://slack.com/api") do |f|
      f.request :json
      f.response :json
      f.adapter Faraday.default_adapter
    end

    # Open DM channel
    dm_response = conn.post("conversations.open") do |req|
      req.headers["Authorization"] = "Bearer #{token}"
      req.body = { users: user_slack_id }
    end

    dm_data = dm_response.body
    return unless dm_data["ok"]

    channel_id = dm_data.dig("channel", "id")

    # Send message
    conn.post("chat.postMessage") do |req|
      req.headers["Authorization"] = "Bearer #{token}"
      req.body = message.merge(channel: channel_id)
    end
  end

  def find_user_slack_id(user, slack_integration)
    # Look up user's email in Slack workspace
    conn = Faraday.new(url: "https://slack.com/api") do |f|
      f.request :json
      f.response :json
      f.adapter Faraday.default_adapter
    end

    response = conn.get("users.lookupByEmail") do |req|
      req.headers["Authorization"] = "Bearer #{slack_integration.decrypted_access_token}"
      req.params["email"] = user.email
    end

    data = response.body
    data["ok"] ? data.dig("user", "id") : nil
  rescue StandardError => e
    Rails.logger.warn("[SlackNotificationJob] Could not find Slack user for #{user.email}: #{e.message}")
    nil
  end
end
