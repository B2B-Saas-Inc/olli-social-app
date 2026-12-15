# frozen_string_literal: true

# Sends the email for one notification. Delivery goes through the app's
# Action Mailer method, which in production is PostHog's transactional email
# API (PosthogEmailDelivery), in the shared Olli Social layout.
#
# The user's email preference is read again here, just before the send, so
# switching email off also stops emails that were already queued.
class NotificationEmailJob < ApplicationJob
  queue_as :default

  def perform(notification_id)
    notification = Notification.includes(:user, :workspace).find_by(id: notification_id)
    return unless notification && sendable?(notification)

    message_for(notification)&.deliver_now
  end

  private

  def sendable?(notification)
    user = notification.user
    workspace = notification.workspace
    return false if user.email.blank?
    return false unless NotificationOrchestratorService.email_type?(notification.notification_type)
    return false unless workspace.workspace_memberships.status_active.exists?(user_id: user.id)

    NotificationPreference.channel_enabled_for?(user, workspace, notification.notification_type, :email)
  end

  def message_for(notification)
    return NotificationMailer.general_notification(notification.user, notification) unless notification.notification_type == "amplification_request"

    post = AmplificationPost.find_by(id: notification.data&.dig("amplification_post_id"))
    unless post
      Rails.logger.warn("[NotificationEmailJob] AmplificationPost not found for notification #{notification.id}")
      return
    end

    AmplificationMailer.amplification_request(notification.user, post, notification.workspace)
  end
end
