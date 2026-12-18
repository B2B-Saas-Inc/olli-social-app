# frozen_string_literal: true

require "rails_helper"

RSpec.describe PostMetricsSyncJob do
  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:graph) { Meta::OAuthService.graph_url }
  let!(:account) { create(:social_account, workspace: workspace, user: user, platform_name: "instagram", external_id: "ig-1") }

  before { allow(Amplification::Metrics).to receive(:new).and_return(instance_double(Amplification::Metrics, call: 0)) }

  it "imports posts made outside Olli, then reads their numbers in the same run" do
    stub_request(:get, "#{graph}/ig-1/media").with(query: hash_including({}))
                                             .to_return(body: { data: [{ id: "m1", caption: "Hi", timestamp: 2.days.ago.iso8601,
                                                                         permalink: "https://www.instagram.com/p/m1/" }] }.to_json)
    stub_request(:get, "#{graph}/m1").with(query: hash_including("fields" => "like_count,comments_count"))
                                     .to_return(body: { like_count: 8, comments_count: 2 }.to_json)

    described_class.perform_now(workspace.id)

    event = workspace.calendar_events.sole
    expect(event).to be_imported
    expect(event.post_metrics).to include("likes" => 8, "comments" => 2)
  end

  it "still reads known posts when the import fails" do
    published_post(account, "m0")
    stub_request(:get, "#{graph}/ig-1/media").with(query: hash_including({})).to_return(status: 500)
    stub_request(:get, "#{graph}/m0").with(query: hash_including({})).to_return(body: { like_count: 1, comments_count: 0 }.to_json)

    described_class.perform_now(workspace.id)

    expect(workspace.calendar_events.sole.post_metrics).to include("likes" => 1)
  end

  it "tells the agents when it read new numbers, and only then", :aggregate_failures do
    published_post(account, "m0")
    stub_request(:get, "#{graph}/ig-1/media").with(query: hash_including({})).to_return(body: { data: [] }.to_json)
    stub_request(:get, "#{graph}/m0").with(query: hash_including({})).to_return(body: { like_count: 1, comments_count: 0 }.to_json)

    expect { described_class.perform_now(workspace.id) }
      .to have_enqueued_job(Agents::EventJob).with("metrics_synced", workspace.id, nil)
    expect { described_class.perform_now(workspace.id) }.not_to have_enqueued_job(Agents::EventJob)
  end

  it "imports nothing for a manual X sync" do
    stub_request(:get, /api\.x\.com|api\.twitter\.com/).to_return(body: { data: [] }.to_json)

    described_class.perform_now(workspace.id, ["twitter"])

    expect(a_request(:get, %r{/ig-1/media})).not_to have_been_made
  end
end
