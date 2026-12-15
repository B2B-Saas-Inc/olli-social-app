# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::VisitorHash do
  include ActiveSupport::Testing::TimeHelpers

  def request_for(ip: "203.0.113.5", agent: "Mozilla/5.0", headers: {})
    ActionDispatch::Request.new(Rack::MockRequest.env_for("/", { "REMOTE_ADDR" => ip, "HTTP_USER_AGENT" => agent }.merge(headers)))
  end

  around do |example|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rails.cache = original
  end

  it "gives the same visitor the same hash on one day, and a different one on another", :aggregate_failures do
    first = described_class.for(request_for, scope: "page-1")
    expect(described_class.for(request_for, scope: "page-1")).to eq(first)
    expect(described_class.for(request_for(ip: "203.0.113.6"), scope: "page-1")).not_to eq(first)
    expect(described_class.for(request_for, scope: "page-2")).not_to eq(first)

    travel_to(1.day.from_now) { expect(described_class.for(request_for, scope: "page-1")).not_to eq(first) }
  end

  it "holds nothing that is the address itself" do
    expect(described_class.for(request_for, scope: "p")).to match(/\A[0-9a-f]{16}\z/)
  end

  it "counts nobody who asks not to be tracked", :aggregate_failures do
    expect(described_class.for(request_for(headers: { "HTTP_SEC_GPC" => "1" }), scope: "p")).to be_nil
    expect(described_class.for(request_for(headers: { "HTTP_DNT" => "1" }), scope: "p")).to be_nil
  end
end
