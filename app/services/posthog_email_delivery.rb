# frozen_string_literal: true

# Action Mailer delivery method for PostHog's transactional email API. Mailers
# keep rendering their own subject and bodies; only the send changes.
# Errors (PostHog::EmailError) reach the caller. The SDK retries uncertain
# outcomes itself, reusing one idempotency key.
class PosthogEmailDelivery
  CLIENT_LOCK = Mutex.new

  class << self
    attr_writer :client

    # One client per process, built on first send so it is not shared across a fork.
    def client
      CLIENT_LOCK.synchronize { @client ||= build_client }
    end

    private

    # POSTHOG_HOST is not used here: it may point at a reverse proxy, which must
    # not receive the secret key.
    def build_client
      client = PostHog::Client.new(
        api_key: ENV.fetch("POSTHOG_API_KEY"),
        secret_key: ENV.fetch("POSTHOG_SECRET_KEY"),
        host: ENV.fetch("POSTHOG_EMAIL_HOST", "https://us.i.posthog.com"),
        # The SDK loads flag definitions with the secret key even though this
        # client only sends email, so keep that off the send path and rare.
        feature_flags_async_load: true,
        feature_flags_polling_interval: 1.day.to_i
      )
      at_exit { client.shutdown(timeout: 5) }
      client
    end
  end

  attr_reader :settings
  # Set by ApplicationMailer for each message.
  attr_accessor :template_key, :distinct_id

  def initialize(settings = {})
    @settings = settings
  end

  def deliver!(mail)
    ensure_sendable!(mail)

    self.class.client.emails.send(
      to: mail.to.first,
      template_key: template_key,
      subject: mail.subject,
      html: body_of(mail.html_part, mail, "text/html"),
      text: body_of(mail.text_part, mail, "text/plain"),
      from: mail[:from].formatted.first,
      reply_to: mail.reply_to,
      distinct_id: distinct_id,
      # Keeps subjects off events, and reset, confirmation and invitation links unrewritten.
      sensitive: true
    )
  end

  private

  # Fail loudly rather than drop part of a message.
  def ensure_sendable!(mail)
    return if Array(mail.to).one? && mail.cc.blank? && mail.bcc.blank? && mail.attachments.empty?

    raise ArgumentError, "PostHog email delivery takes one recipient and no cc, bcc or attachments"
  end

  def body_of(part, mail, mime_type)
    return part.decoded if part

    mail.decoded if !mail.multipart? && mail.mime_type == mime_type
  end
end
