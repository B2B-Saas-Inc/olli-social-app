# frozen_string_literal: true

require "rails_helper"

RSpec.describe FollowerSnapshotJob do
  let(:followers_url) { %r{\Ahttps://api\.linkedin\.com/rest/memberFollowersCount} }
  let!(:integration) { create(:integration, access_token: "token-abc") }

  before do
    allow(Rails.error).to receive(:report).and_call_original
    allow(Rails.application.config.circuit_breakers[:linkedin]).to receive(:call).and_yield
  end

  it "reports a failed follower fetch once" do
    stub_request(:get, followers_url).to_return(status: 400)

    described_class.new.perform

    expect(Rails.error).to have_received(:report).once
    expect(Rails.error).to have_received(:report).with(
      an_instance_of(Faraday::BadRequestError),
      handled: true,
      context: {
        user_id: integration.user_id,
        feature: "linkedin_sync",
        workspace_id: integration.workspace_id,
        integration_id: integration.id,
        sync_stage: "follower_snapshot"
      }
    )
    expect(FollowerSnapshot.count).to eq(0)
  end

  it "still records the other connections" do
    other = create(:integration, access_token: "token-def")
    stub_request(:get, followers_url)
      .to_return(status: 200, body: { elements: [{ memberFollowersCount: 42 }] }.to_json)
    stub_request(:get, followers_url).with(headers: { "Authorization" => "Bearer token-abc" })
                                     .to_return(status: 429)

    described_class.new.perform

    expect(Rails.error).to have_received(:report).once
    expect(FollowerSnapshot.pluck(:integration_id, :follower_count)).to eq([[other.id, 42]])
  end
end
