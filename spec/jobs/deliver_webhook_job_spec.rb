# frozen_string_literal: true

require "rails_helper"

RSpec.describe DeliverWebhookJob do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace) }
  let(:endpoint) { workspace.webhook_endpoints.create!(url: "https://hooks.example.com/olli", events: %w[post.published]) }
  let(:payload) { { "event" => "post.published", "data" => { "calendar_event_id" => "abc" } } }
  let(:delivery) { endpoint.deliveries.create!(event: "post.published", payload: payload, next_attempt_at: Time.current) }

  it "posts the JSON body with the signed headers and records the delivery on a 2xx", :aggregate_failures do
    captured = nil
    stub = stub_request(:post, endpoint.url).with do |request|
      captured = request
      true
    end.to_return(status: 204, body: "secret response body")

    described_class.perform_now(delivery.id)

    expect(stub).to have_been_requested.once
    headers = captured.headers
    body = captured.body
    expect(JSON.parse(body)).to eq(payload)
    expect(headers["Content-Type"]).to eq("application/json")
    expect(headers["X-Olli-Webhook-Id"]).to eq(endpoint.id)
    expect(headers["X-Olli-Request-Id"]).to eq(delivery.request_id)
    expect(headers["X-Olli-Timestamp"]).to match(/\A\d{10}\z/)
    expected = Webhooks::Signer.signature(secret: endpoint.secret, timestamp: headers["X-Olli-Timestamp"],
                                          request_id: delivery.request_id, body: body)
    expect(headers["X-Olli-Signature"]).to eq(expected)
    expect(delivery.reload).to have_attributes(attempts: 1, last_status_code: 204, next_attempt_at: nil, error_class: nil)
    expect(delivery.delivered_at).to be_present
    expect(delivery.attributes.values.join).not_to include("secret response body")
  end

  it "reuses the same request id on every attempt" do
    stub_request(:post, endpoint.url).to_return(status: 500)

    described_class.perform_now(delivery.id)
    first = delivery.reload.request_id
    described_class.perform_now(delivery.id)

    expect(delivery.reload.request_id).to eq(first)
    expect(WebMock).to have_requested(:post, endpoint.url).with(headers: { "X-Olli-Request-Id" => first }).twice
  end

  it "schedules a retry with growing waits after a non-2xx answer" do
    stub_request(:post, endpoint.url).to_return(status: 503, body: "<html>nope</html>")
    freeze_time do
      expect { described_class.perform_now(delivery.id) }.to have_enqueued_job(described_class).with(delivery.id).at(1.minute.from_now)
      expect(delivery.reload).to have_attributes(attempts: 1, last_status_code: 503, delivered_at: nil, next_attempt_at: 1.minute.from_now)

      expect { described_class.perform_now(delivery.id) }.to have_enqueued_job(described_class).at(5.minutes.from_now)
      expect(delivery.reload.attempts).to eq(2)
    end
  end

  it "treats a redirect as a failure" do
    stub_request(:post, endpoint.url).to_return(status: 302, headers: { "Location" => "https://elsewhere.example.com" })

    described_class.perform_now(delivery.id)

    expect(delivery.reload).to have_attributes(last_status_code: 302, delivered_at: nil)
  end

  it "records only the error class when the call times out" do
    stub_request(:post, endpoint.url).to_timeout

    expect { described_class.perform_now(delivery.id) }.to have_enqueued_job(described_class)

    expect(delivery.reload).to have_attributes(attempts: 1, last_status_code: nil, error_class: "Faraday::ConnectionFailed", delivered_at: nil)
  end

  it "gives up after #{WebhookDelivery::MAX_ATTEMPTS} attempts" do
    stub_request(:post, endpoint.url).to_return(status: 500)
    delivery.update!(attempts: WebhookDelivery::MAX_ATTEMPTS - 1)

    expect { described_class.perform_now(delivery.id) }.not_to have_enqueued_job(described_class)

    expect(delivery.reload).to have_attributes(attempts: WebhookDelivery::MAX_ATTEMPTS, next_attempt_at: nil, delivered_at: nil)
  end

  it "keeps its retries inside 24 hours" do
    expect(WebhookDelivery::BACKOFF.sum).to be <= 24.hours
    stub_request(:post, endpoint.url).to_return(status: 500)
    delivery.update!(attempts: 6, created_at: 23.hours.ago)

    expect { described_class.perform_now(delivery.id) }.not_to have_enqueued_job(described_class)
    expect(delivery.reload.next_attempt_at).to be_nil
  end

  it "does nothing for a delivery already made" do
    delivery.update!(delivered_at: Time.current)
    stub = stub_request(:post, endpoint.url)

    described_class.perform_now(delivery.id)

    expect(stub).not_to have_been_requested
  end

  it "stops when the endpoint is switched off" do
    endpoint.update!(active: false)
    stub = stub_request(:post, endpoint.url)

    described_class.perform_now(delivery.id)

    expect(stub).not_to have_been_requested
    expect(delivery.reload.next_attempt_at).to be_nil
  end

  it "does not retry a test call" do
    test_delivery = endpoint.deliveries.create!(event: "post.published", payload: Webhooks::Payload.test(workspace.id).deep_stringify_keys)
    stub_request(:post, endpoint.url).to_return(status: 500)

    expect { described_class.perform_now(test_delivery.id) }.not_to have_enqueued_job(described_class)
    expect(test_delivery.reload).to have_attributes(attempts: 1, last_status_code: 500, next_attempt_at: nil)
  end

  it "refuses an address that resolves to a private network outside development and test" do
    allow(Rails.env).to receive(:local?).and_return(false)
    allow(IPSocket).to receive(:getaddress).with("hooks.example.com").and_return("10.0.0.5")
    stub = stub_request(:post, endpoint.url)

    described_class.perform_now(delivery.id)

    expect(stub).not_to have_been_requested
    expect(delivery.reload.error_class).to eq("SsrfGuard::UnsafeUrlError")
  end
end
