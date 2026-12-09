# frozen_string_literal: true

module BioPages
  # Sends a sign-up to the page's webhook. A receiver that is down is tried again
  # over the next hours; after the last try the sign-up is marked failed, and the
  # owner can send it again from the app. The list download is always complete.
  class SignupWebhookJob < ApplicationJob
    queue_as :integrations

    MAX_ATTEMPTS = 5

    # The last try is handled in perform, so the sign-up is marked failed there.
    retry_on WebhookDelivery::Failed, wait: :polynomially_longer, attempts: MAX_ATTEMPTS
    discard_on ActiveRecord::RecordNotFound

    def perform(signup_id)
      signup = BioSignup.find(signup_id)
      form = signup.bio_page.signup_form
      return signup.update_columns(webhook_status: nil, updated_at: Time.current) unless form.webhook_url

      signup.update_columns(webhook_attempts: signup.webhook_attempts + 1, updated_at: Time.current)
      deliver(signup, form)
      signup.update_columns(webhook_status: "delivered", webhook_delivered_at: Time.current, webhook_error: nil, updated_at: Time.current)
    rescue WebhookDelivery::Failed => e
      last = executions >= MAX_ATTEMPTS
      signup&.update_columns(webhook_error: e.message.first(200), updated_at: Time.current,
                             **(last ? { webhook_status: "failed" } : {}))
      raise unless last
    end

    # The body a receiver gets for a sign-up.
    def self.payload(signup, event: "bio_page.signup")
      page = signup.bio_page
      { event: event, id: signup.id, data: { name: signup.name, email: signup.email, signed_up_at: signup.created_at.iso8601 },
        page: { id: page.id, handle: page.handle, url: page.url } }
    end

    private

    def deliver(signup, form)
      body = self.class.payload(signup)
      WebhookDelivery.new(form.webhook_url, form.secret).call(event: body[:event], id: body[:id], data: body[:data], page: body[:page])
    end
  end
end
