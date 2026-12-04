# frozen_string_literal: true

class SlackNotificationJob < ApplicationJob
  # Slack answered, but not with success. Reported and not retried: a missing
  # scope or a revoked token fails the same way every time.
  class DeliveryError < StandardError
    attr_reader :code

    def initialize(method_name, response)
      body = response.body.is_a?(Hash) ? response.body : {}
      @code = body["error"].presence || "HTTP #{response.status}"
      needed = " (needs #{body["needed"]})" if body["needed"].present?
      super("#{method_name} failed: #{@code}#{needed}")
    end
  end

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

    unless slack_integration
      Rails.logger.info("[SlackNotificationJob] No active Slack connection for workspace #{workspace_id}")
      return
    end

    # Build Slack message payload
    message = build_slack_message(notification)
    conn = slack_connection(slack_integration.access_token)

    # Send via Slack API
    user_slack_id = find_user_slack_id(conn, user)
    send_slack_dm(conn, user_slack_id: user_slack_id, message: message) if user_slack_id
  rescue DeliveryError => e
    report_failure(e, user_id: user_id, workspace_id: workspace_id, notification_id: notification_id)
  rescue ActiveRecord::RecordNotFound => e
    Rails.logger.warn("[SlackNotificationJob] Record not found: #{e.message}")
  end

  private

  def build_slack_message(notification)
    link = notification.data["link"]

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
        if link
          {
            type: "actions",
            elements: [
              {
                type: "button",
                text: { type: "plain_text", text: "View in Olli" },
                url: "#{ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")}#{link}",
                action_id: "view_notification"
              }
            ]
          }
        end
      ].compact
    }
  end

  def send_slack_dm(conn, user_slack_id:, message:)
    # Open DM channel
    dm = slack_result("conversations.open", conn.post("conversations.open", { users: user_slack_id }))

    # Send message
    channel_id = dm.dig("channel", "id")
    slack_result("chat.postMessage", conn.post("chat.postMessage", message.merge(channel: channel_id)))
  end

  # Looks the member up by email in the Slack workspace. Having no match there is
  # expected of some members, so it is logged and not reported. A network error
  # is left to retry_on.
  def find_user_slack_id(conn, user)
    response = conn.get("users.lookupByEmail", { email: user.email })
    slack_result("users.lookupByEmail", response).dig("user", "id")
  rescue DeliveryError => e
    raise unless e.code == "users_not_found"

    Rails.logger.warn("[SlackNotificationJob] No Slack member has the email of user #{user.id}: #{e.message}")
    nil
  end

  def slack_connection(token)
    Faraday.new(url: "https://slack.com/api", headers: { "Authorization" => "Bearer #{token}" }) do |f|
      f.request :json
      f.response :json
      f.adapter Faraday.default_adapter
    end
  end

  # The body of a successful call. Slack reports most refusals with HTTP 200 and
  # ok: false.
  def slack_result(method_name, response)
    body = response.body
    return body if body.is_a?(Hash) && body["ok"]

    raise DeliveryError.new(method_name, response)
  end

  def report_failure(error, context)
    ids = context.map { |key, value| "#{key}=#{value}" }.join(" ")
    Rails.logger.error("[SlackNotificationJob] Slack DM not sent: #{error.message} #{ids}")
    Rails.error.report(error, handled: true, context: context.merge(feature: "slack_notification"))
  end
end
