# frozen_string_literal: true

class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("RESEND_FROM_EMAIL", "noreply@olli.social")
  layout false

  private

  def frontend_url
    ENV.fetch("FRONTEND_URL", "https://app.olli.social")
  end
end
