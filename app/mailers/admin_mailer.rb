# frozen_string_literal: true

class AdminMailer < ApplicationMailer
  default to: ENV.fetch("ADMIN_EMAIL", "admin@ollisocial.com")

  def contact_sales_inquiry(name:, company:, email:, user_count:, message:)
    @name = name
    @company = company
    @email = email
    @user_count = user_count
    @message = message

    mail(
      subject: "New Contact Sales Inquiry from #{name} (#{company})",
      from: ENV.fetch("RESEND_FROM_EMAIL", "noreply@ollisocial.com"),
      reply_to: email
    )
  end
end
