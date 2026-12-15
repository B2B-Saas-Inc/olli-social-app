# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::SignupWebhookJob do
  let(:page) do
    create(:bio_page, handle: "acme", settings: { "form" => { "enabled" => true, "webhook_url" => "https://hooks.example/in" } })
  end
  let(:signup) { create(:bio_signup, bio_page: page, webhook_status: "pending") }

  before do
    allow(Addrinfo).to receive(:getaddrinfo).and_call_original
    allow(Addrinfo).to receive(:getaddrinfo).with("hooks.example", 443, :INET, :STREAM).and_return([Addrinfo.ip("93.184.216.34")])
  end

  it "sends the sign-up and marks it delivered", :aggregate_failures do
    stub_request(:post, "https://hooks.example/in").to_return(status: 200)

    described_class.perform_now(signup.id)

    expect(signup.reload).to have_attributes(webhook_status: "delivered", webhook_attempts: 1, webhook_error: nil)
    expect(signup.webhook_delivered_at).to be_present
    expect(WebMock).to(have_requested(:post, "https://hooks.example/in").with do |request|
      body = JSON.parse(request.body)
      body["event"] == "bio_page.signup" && body["data"]["email"] == signup.email && body["page"]["handle"] == "acme"
    end)
  end

  it "tries again later when the receiver is down, keeping what went wrong", :aggregate_failures do
    stub_request(:post, "https://hooks.example/in").to_return(status: 503)

    expect { described_class.perform_now(signup.id) }.to have_enqueued_job(described_class)
    expect(signup.reload).to have_attributes(webhook_status: "pending", webhook_attempts: 1, webhook_error: "The address answered 503.")
  end

  it "gives up after the last try and marks it failed", :aggregate_failures do
    stub_request(:post, "https://hooks.example/in").to_return(status: 503)
    job = described_class.new(signup.id)
    job.executions = described_class::MAX_ATTEMPTS - 1

    job.perform_now

    expect(signup.reload).to have_attributes(webhook_status: "failed", webhook_error: "The address answered 503.")
  end

  it "does nothing once the owner has removed the webhook" do
    page.update!(settings: { "form" => { "enabled" => true } })

    described_class.perform_now(signup.id)

    expect(WebMock).not_to have_requested(:post, "https://hooks.example/in")
    expect(signup.reload.webhook_status).to be_nil
  end
end
