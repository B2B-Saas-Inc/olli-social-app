# frozen_string_literal: true

class NotificationOrchestratorService
  SLACK_NOTIFICATION_TYPES = %w[
    amplification_request amplification_completed
    campaign_assigned campaign_completed
    support_ticket_reply
    calendar_reminder content_published
  ].freeze

  # Types that can send an email, each under its category's Email switch in
  # Settings > Notifications. billing_alert and system_announcement are left
  # out: BillingMailer and ConnectionMailer already email those events.
  EMAIL_NOTIFICATION_TYPES = %w[
    amplification_request
    campaign_assigned
    support_ticket_reply
    calendar_reminder content_published content_failed
    automation_failed automation_disabled bio_link_disabled
  ].freeze

  def self.email_type?(notification_type)
    EMAIL_NOTIFICATION_TYPES.include?(notification_type.to_s)
  end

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
    send_slack_notification if should_send_slack? && pref.channel_enabled?(@notification.notification_type, :slack)

    # 3. Email (if enabled and type is supported)
    send_email_notification if should_send_email? && pref.channel_enabled?(@notification.notification_type, :email)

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

  # NotificationEmailJob reads the preference again when it sends.
  def send_email_notification
    NotificationEmailJob.perform_later(@notification.id)
  rescue StandardError => e
    Rails.logger.error("[NotificationOrchestrator] Email notification scheduling failed: #{e.message}")
  end

  def should_send_slack?
    SLACK_NOTIFICATION_TYPES.include?(@notification.notification_type) &&
      slack_integration_active?
  end

  def should_send_email?
    self.class.email_type?(@notification.notification_type)
  end

  def slack_integration_active?
    @workspace.integrations.exists?(platform: "slack", status: :active)
  end
end
