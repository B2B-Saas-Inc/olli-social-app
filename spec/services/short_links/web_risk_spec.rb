# frozen_string_literal: true

require "rails_helper"

RSpec.describe ShortLinks::WebRisk do
  around do |example|
    ENV["WEB_RISK_API_KEY"] = "test-key"
    example.run
  ensure
    ENV.delete("WEB_RISK_API_KEY")
  end

  before { allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new) }

  def stub_lookup(url, body)
    stub_request(:get, "https://webrisk.googleapis.com/v1/uris:search")
      .with(query: hash_including("uri" => url, "key" => "test-key"))
      .to_return(body: body.to_json, headers: { "Content-Type" => "application/json" })
  end

  it "lists a link Web Risk names as a threat, and asks only once" do
    request = stub_lookup("https://bad.example.com/x", threat: { threatTypes: ["MALWARE"], expireTime: 1.hour.from_now.iso8601 })

    2.times { expect(described_class.unsafe(["https://bad.example.com/x"])).to eq(["https://bad.example.com/x"]) }
    expect(request).to have_been_requested.once
  end

  it "passes a link Web Risk has nothing on" do
    stub_lookup("https://example.com/", {})

    expect(described_class.unsafe(["https://example.com/"])).to eq([])
  end

  it "passes a link when Web Risk doesn't answer" do
    stub_request(:get, /webrisk\.googleapis\.com/).to_timeout

    expect(described_class.unsafe(["https://example.com/"])).to eq([])
  end

  it "asks nothing without an API key" do
    ENV.delete("WEB_RISK_API_KEY")

    expect(described_class.unsafe(["https://example.com/"])).to eq([])
  end
end
