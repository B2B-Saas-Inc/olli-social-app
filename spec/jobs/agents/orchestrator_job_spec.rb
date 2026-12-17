# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::OrchestratorJob do
  let(:workspace) { create(:workspace) }
  let(:record) do
    AgentRun.create!(workspace: workspace, user: workspace.owner, agent: "orchestrator", trigger: "user",
                     status: "queued", input: { "goal" => "Hi", "platforms" => ["linkedin"] },
                     trace_id: "t", span_id: "s")
  end

  it "runs the queued record" do
    allow(Agents::Orchestrator).to receive(:run)
    described_class.perform_now(record.id)
    expect(Agents::Orchestrator).to have_received(:run).with(hash_including(record: record, trigger: "user"))
  end

  it "marks the run halted when agents were turned off after it was queued" do
    allow(FeatureFlagService).to receive(:enabled?).and_return(false)
    described_class.perform_now(record.id)
    expect(record.reload).to have_attributes(status: "halted", error: /not turned on/)
  end

  it "leaves a run that already started alone" do
    record.update!(status: "running")
    allow(Agents::Orchestrator).to receive(:run)
    described_class.perform_now(record.id)
    expect(Agents::Orchestrator).not_to have_received(:run)
  end
end
