# frozen_string_literal: true

class NotificationMailer < ApplicationMailer
  default from: ENV.fetch("RESEND_FROM_EMAIL", "noreply@olli.social")

  def amplification_notification(user, notification)
    @user = user
    @notification = notification
    @metadata = notification.metadata || {}
    @frontend_url = ENV.fetch("FRONTEND_URL", "https://app.olli.social")

    mail(
      to: user.email,
      subject: "New Amplification Request - #{notification.title}"
    )
  end

  def general_notification(user, notification)
    @user = user
    @notification = notification
    @frontend_url = ENV.fetch("FRONTEND_URL", "https://app.olli.social")

    mail(
      to: user.email,
      subject: notification.title
    )
  end
end

