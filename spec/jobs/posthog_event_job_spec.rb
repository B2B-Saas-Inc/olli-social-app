# frozen_string_literal: true

require "rails_helper"

RSpec.describe PosthogEventJob do
  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("POSTHOG_API_KEY").and_return("phc_test")
  end

  it "posts an event larger than the SDK's 32 KB limit to the ingest host" do
    request = stub_request(:post, "https://us.i.posthog.com/i/v0/e/").to_return(status: 200)

    described_class.perform_now(distinct_id: "u1", event: "$ai_generation",
                                properties: { "$ai_input" => "x" * 60_000 })

    expect(request).to have_been_requested
  end

  it "keeps its arguments out of the logs" do
    expect(described_class.log_arguments).to be(false)
  end
end
