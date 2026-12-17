# frozen_string_literal: true

require "rails_helper"

RSpec.describe Recurring::AgentContextUpkeepJob do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:author) { workspace.owner }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    create(:calendar_event, workspace: workspace, user: author, status: :published, published_at: 2.days.ago,
                            content: "A post.")
  end

  it "retires insights past their date" do
    insight = ContextEntry.create!(workspace: workspace, kind: "insight", body: "Mondays work.", source_type: "agent",
                                   expires_at: 1.hour.ago)
    described_class.perform_now
    expect(insight.reload.status).to eq("retired")
  end

  it "asks the steward for authors who posted since their card" do
    expect { described_class.perform_now }
      .to have_enqueued_job(Agents::ContextStewardJob).with(workspace.id, [author.id])
  end

  it "skips authors whose card is newer than their last post" do
    ContextEntry.create!(workspace: workspace, kind: "voice", body: "Short.", author: author, source_type: "agent",
                         source_ref: "voice_card")
    expect { described_class.perform_now }.not_to have_enqueued_job(Agents::ContextStewardJob)
  end

  it "asks the analytics agent once a network has enough posts with numbers", :aggregate_failures do
    expect { described_class.perform_now }.not_to have_enqueued_job(Agents::AnalyticsJob)
    published_with_numbers(workspace, count: 10)
    expect { described_class.perform_now }.to have_enqueued_job(Agents::AnalyticsJob).with(workspace.id)
  end

  it "does nothing where agents are off" do
    allow(FeatureFlagService).to receive(:enabled?).and_return(false)
    expect { described_class.perform_now }.not_to have_enqueued_job(Agents::ContextStewardJob)
  end
end
