# frozen_string_literal: true

class NotificationOrchestratorService
  SLACK_NOTIFICATION_TYPES = %w[
    amplification_request amplification_completed
    campaign_assigned campaign_completed
    support_ticket_reply
    content_published
  ].freeze

  EMAIL_NOTIFICATION_TYPES = %w[
    amplification_request
    campaign_assigned
    support_ticket_reply
    content_published
  ].freeze

  def initialize(workspace:, user:, notification:)
    @workspace = workspace
    @user = user
    @notification = notification
  end

  def deliver!
    pref = NotificationPreference.for(@user, @workspace)

    # 1. In-app notification via ActionCable broadcast (if enabled)
    broadcast_in_app if pref.channel_enabled?(@notification.notification_type, :in_app)

    # 2. Slack DM (if enabled and type is supported)
    if should_send_slack? && pref.channel_enabled?(@notification.notification_type, :slack)
      send_slack_notification
    end

    # 3. Email (if enabled and type is supported)
    if should_send_email? && pref.channel_enabled?(@notification.notification_type, :email)
      send_email_notification
    end

    @notification
  end

  private

  def broadcast_in_app
    BroadcastService.broadcast_notification(
      user: @user,
      workspace: @workspace,
      notification: @notification
    )
  rescue StandardError => e
    Rails.logger.error("[NotificationOrchestrator] In-app broadcast failed: #{e.message}")
  end

  def send_slack_notification
    SlackNotificationJob.perform_later(@user.id, @notification.id, @workspace.id)
  rescue StandardError => e
    Rails.logger.error("[NotificationOrchestrator] Slack notification scheduling failed: #{e.message}")
  end

  def send_email_notification
    case @notification.notification_type
    when "amplification_request"
      post = AmplificationPost.find_by(id: @notification.data&.dig("amplification_post_id"))
      if post
        AmplificationMailer.amplification_request(@user, post, @workspace).deliver_later
      else
        Rails.logger.warn("[NotificationOrchestrator] AmplificationPost not found for notification #{@notification.id}")
      end
    else
      NotificationMailer.general_notification(@user, @notification).deliver_later
    end
  rescue StandardError => e
    Rails.logger.error("[NotificationOrchestrator] Email notification scheduling failed: #{e.message}")
  end

  def should_send_slack?
    SLACK_NOTIFICATION_TYPES.include?(@notification.notification_type) &&
      slack_integration_active?
  end

  def should_send_email?
    EMAIL_NOTIFICATION_TYPES.include?(@notification.notification_type)
  end

  def slack_integration_active?
    @workspace.integrations.exists?(platform: "slack", status: :active)
  end
end
