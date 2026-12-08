# frozen_string_literal: true

require "rails_helper"

RSpec.describe Threads::OAuthService do
  before do
    stub_const("ENV", ENV.to_h.merge("THREADS_APP_ID" => "tid", "THREADS_APP_SECRET" => "fixture-secret",
                                     "THREADS_REDIRECT_URI" => "https://api.test/v1/integrations/threads/callback"))
  end

  it "logs the step and Meta's reason when Threads refuses the code, without the secret or code" do
    stub_request(:post, "#{described_class::GRAPH}/oauth/access_token").to_return(
      status: 400, body: { error: { message: "Error validating client secret.", type: "OAuthException", code: 101, fbtrace_id: "trace" } }.to_json
    )
    logged = []
    allow(Rails.logger).to receive(:error) { |line| logged << line }

    expect { described_class.exchange("one-time-code") }.to raise_error(Social::PublishError, /Threads sign-in failed/)
    expect(logged.join).to include("code_exchange", "status=400", "code=101", "Error validating client secret.", "fbtrace_id=trace")
    expect(logged.join).not_to include("fixture-secret", "one-time-code")
  end

  it "names the long-lived exchange when that step is refused" do
    stub_request(:post, "#{described_class::GRAPH}/oauth/access_token").to_return(body: { access_token: "short", user_id: 42 }.to_json)
    stub_request(:get, %r{\A#{described_class::GRAPH}/access_token}).to_return(
      status: 400, body: { error: { message: "Unsupported request", type: "OAuthException", code: 100 } }.to_json
    )
    logged = []
    allow(Rails.logger).to receive(:error) { |line| logged << line }

    expect { described_class.exchange("code") }.to raise_error(Social::PublishError)
    expect(logged.join).to include("long_lived_exchange", "Unsupported request")
    expect(logged.join).not_to include("fixture-secret", "short")
  end
end
