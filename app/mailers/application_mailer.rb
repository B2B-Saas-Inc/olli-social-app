# frozen_string_literal: true

class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("RESEND_FROM_EMAIL", "noreply@ollisocial.com")
  layout false

  private

  def frontend_url
    ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")
  end
end
