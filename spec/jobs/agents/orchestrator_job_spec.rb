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

  describe "after the run" do
    include ActiveJob::TestHelper

    let(:draft) { create(:draft, workspace: workspace, user: workspace.owner) }

    before do
      allow(Agents::Orchestrator).to receive(:run) do
        record.update!(status: "succeeded", output: { "drafts" => [{ "draft_id" => draft.id }] })
        record
      end
    end

    it "asks the scheduling agent for times for the drafts" do
      allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
      expect { described_class.perform_now(record.id) }
        .to have_enqueued_job(Agents::SchedulerJob).with(workspace.id, [draft.id], workspace.owner.id, "agent")
    end

    it "does not when the scheduling agent is stopped" do
      allow(FeatureFlagService).to receive(:enabled?) { |name, **| %w[ai-agents ai-agents-halt-scheduler].include?(name) }
      expect { described_class.perform_now(record.id) }.not_to have_enqueued_job(Agents::SchedulerJob)
    end
  end

  it "leaves a run that already started alone" do
    record.update!(status: "running")
    allow(Agents::Orchestrator).to receive(:run)
    described_class.perform_now(record.id)
    expect(Agents::Orchestrator).not_to have_received(:run)
  end
end
