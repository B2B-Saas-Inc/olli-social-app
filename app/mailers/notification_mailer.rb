# frozen_string_literal: true

class NotificationMailer < ApplicationMailer
  def general_notification(user, notification)
    @user = user
    @notification = notification
    @frontend_url = ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")
    # One key per notification type, so PostHog reports each kind separately.
    @posthog_template_key = "notification-#{notification.notification_type}"

    mail(
      to: user.email,
      subject: notification.title
    )
  end
end
