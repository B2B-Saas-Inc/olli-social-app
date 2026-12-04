# frozen_string_literal: true

class AdminMailer < ApplicationMailer
  # Sales inquiries go to the PostHog support inbox once SUPPORT_EMAIL holds its
  # address. ADMIN_EMAIL receives them until then, so no inquiry is lost.
  def self.sales_inbox
    ENV["SUPPORT_EMAIL"].presence || ENV["ADMIN_EMAIL"].presence || "admin@ollisocial.com"
  end

  def contact_sales_inquiry(name:, company:, email:, user_count:, message:)
    @name = name
    @company = company
    @email = email
    @user_count = user_count
    @message = message

    mail(
      to: self.class.sales_inbox,
      subject: "New Contact Sales Inquiry from #{name} (#{company})",
      reply_to: email
    )
  end
end
