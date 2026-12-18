# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Events::InsightRefresh do
  let(:workspace) { create(:workspace) }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(Agents::Analytics).to receive(:run).and_return(:ran)
  end

  def analytics_run(at)
    AgentRun.create!(workspace: workspace, agent: "analytics", trigger: "schedule", status: "succeeded",
                     trace_id: "t", span_id: SecureRandom.uuid, created_at: at)
  end

  it "updates the insights once enough data has numbers" do
    published_with_numbers(workspace, count: 10)
    described_class.new(workspace).call
    expect(Agents::Analytics).to have_received(:run)
      .with(workspace: workspace, user: nil, trigger: "event", input: { "event" => "metrics_synced" })
  end

  it "waits for five new posts with numbers since the last run", :aggregate_failures do
    published_with_numbers(workspace, count: 10) # 1 to 10 days ago
    analytics_run(4.5.days.ago)
    expect(described_class.new(workspace).call).to eq("too few new posts with numbers")

    AgentRun.where(agent: "analytics").update_all(created_at: 5.5.days.ago)
    expect(described_class.new(workspace).call).to eq(:ran)
  end

  it "runs at most once every three days" do
    published_with_numbers(workspace, count: 10)
    analytics_run(2.days.ago)
    expect(described_class.new(workspace).call).to eq("ran recently")
  end

  it "doesn't count posts without numbers" do
    published_with_numbers(workspace, count: 10, likes: 0).each do |post|
      post.update!(linkedin_metrics: {})
    end
    expect(described_class.new(workspace).call).to eq("too few new posts with numbers")
  end
end
