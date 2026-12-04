# frozen_string_literal: true

class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("RESEND_FROM_EMAIL", "noreply@ollisocial.com")
  layout false

  after_action :label_for_posthog

  private

  # PostHog groups sends by template key and files their events on the
  # recipient's person.
  def label_for_posthog
    delivery = message.delivery_method
    return unless delivery.is_a?(PosthogEmailDelivery)

    delivery.template_key = "#{mailer_name.delete_suffix("_mailer")}-#{action_name}"
    recipient = @user || @owner || User.find_by(email: message.to&.first)
    delivery.distinct_id = recipient&.id&.to_s
  end

  def frontend_url
    ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")
  end
end
