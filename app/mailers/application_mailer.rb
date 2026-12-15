# frozen_string_literal: true

class ApplicationMailer < ActionMailer::Base
  # The domain must be a verified sender in PostHog, or every send is refused.
  DEFAULT_SENDER = "no-reply@tx.ollisocial.com"

  # RESEND_FROM_EMAIL is the variable's old name, read until deployments set EMAIL_FROM.
  def self.sender_address
    ENV["EMAIL_FROM"].presence || ENV["RESEND_FROM_EMAIL"].presence || DEFAULT_SENDER
  end

  default from: -> { ApplicationMailer.sender_address }
  layout "mailer"
  helper MailerHelper

  after_action :label_for_posthog

  private

  # PostHog groups sends by template key and files their events on the
  # recipient's person.
  def label_for_posthog
    delivery = message.delivery_method
    return unless delivery.is_a?(PosthogEmailDelivery)

    delivery.template_key = @posthog_template_key || "#{mailer_name.delete_suffix("_mailer")}-#{action_name}"
    recipient = @user || @owner || User.find_by(email: message.to&.first)
    delivery.distinct_id = recipient&.id&.to_s
  end

  def frontend_url
    ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")
  end
end
