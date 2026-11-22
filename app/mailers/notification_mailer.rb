# frozen_string_literal: true

class NotificationMailer < ApplicationMailer
  default from: ENV.fetch("RESEND_FROM_EMAIL", "noreply@ollisocial.com")

  def general_notification(user, notification)
    @user = user
    @notification = notification
    @frontend_url = ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")

    mail(
      to: user.email,
      subject: notification.title
    )
  end
end
