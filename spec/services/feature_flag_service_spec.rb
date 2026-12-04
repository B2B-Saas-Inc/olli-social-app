# frozen_string_literal: true

require "rails_helper"

RSpec.describe FeatureFlagService do
  let(:workspace) { create(:workspace) }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:flags_url) { "https://us.i.posthog.com/flags?v=2" }

  before do
    allow(Rails).to receive(:cache).and_return(cache)
    allow(PosthogService).to receive(:capture)
  end

  def answer(**body)
    stub_request(:post, flags_url).to_return(status: 200, body: body.to_json)
  end

  it "reads enabled flags and variants from the /flags response" do
    answer(flags: { "analytics" => { enabled: true }, "amplify" => { enabled: false },
                    "referrals" => { enabled: true, variant: "b" } })

    expect(described_class.flags_for(workspace: workspace, user: nil))
      .to eq("analytics" => true, "amplify" => false, "referrals" => true)
  end

  it "records one exposure per context and value" do
    answer(flags: { "analytics" => { enabled: true } })

    2.times { described_class.enabled?("analytics", workspace: workspace) }

    expect(PosthogService).to have_received(:capture).once.with(
      hash_including(event: "$feature_flag_called",
                     properties: hash_including("$feature_flag" => "analytics", "$feature_flag_response" => true))
    )
  end

  it "keeps the last known values when PostHog cannot compute flags" do
    answer(flags: { "analytics" => { enabled: true } })
    described_class.flags_for(workspace: workspace, user: nil)
    cache.delete("posthog_ff_all:#{workspace.id}:#{workspace.id}")
    answer(flags: {}, errorsWhileComputingFlags: true)

    expect(described_class.flags_for(workspace: workspace, user: nil)).to eq("analytics" => true)
  end
end
