# frozen_string_literal: true

# Sends mail through PosthogEmailDelivery with PostHog's transactional email
# endpoint stubbed. `posthog_emails` holds each request body that was sent.
RSpec.shared_context "with PostHog email delivery" do
  let(:posthog_emails) { [] }
  let(:posthog_email_client) do
    PostHog::Client.new(api_key: "phc_test", secret_key: "phs_test", host: "https://us.i.posthog.com",
                        feature_flags_async_load: true, disable_singleton_warning: true, email_request_max_retries: 0)
  end

  around do |example|
    previous = ActionMailer::Base.delivery_method
    ActionMailer::Base.delivery_method = :posthog
    example.run
  ensure
    ActionMailer::Base.delivery_method = previous
  end

  before do
    stub_request(:any, /us\.i\.posthog\.com/).to_return(status: 200, body: "{}")
    stub_request(:post, "https://us.posthog.com/api/messaging/send/email/").to_return do |request|
      posthog_emails << JSON.parse(request.body)
      { status: 202, body: { message_id: SecureRandom.uuid }.to_json }
    end
    PosthogEmailDelivery.client = posthog_email_client
  end

  after do
    PosthogEmailDelivery.client = nil
    posthog_email_client.shutdown
  end
end
