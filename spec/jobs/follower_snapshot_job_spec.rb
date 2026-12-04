# frozen_string_literal: true

require "rails_helper"

RSpec.describe FollowerSnapshotJob do
  let(:network_info_url) { %r{\Ahttps://api\.linkedin\.com/rest/memberNetworkInfo} }
  let!(:integration) { create(:integration, platform_settings: { "linkedin_user_id" => "abc123" }) }

  before do
    allow(Rails.error).to receive(:report).and_call_original
    allow(Rails.application.config.circuit_breakers[:linkedin]).to receive(:call).and_yield
  end

  it "reports a failed follower fetch once" do
    stub_request(:get, network_info_url).to_return(status: 400)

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
    other = create(:integration, platform_settings: { "linkedin_user_id" => "def456" })
    stub_request(:get, network_info_url).to_return(status: 200, body: { followerCount: 42 }.to_json)
    stub_request(:get, network_info_url).with(query: hash_including("member" => "urn:li:person:abc123"))
                                        .to_return(status: 429)

    described_class.new.perform

    expect(Rails.error).to have_received(:report).once
    expect(FollowerSnapshot.pluck(:integration_id, :follower_count)).to eq([[other.id, 42]])
  end
end
