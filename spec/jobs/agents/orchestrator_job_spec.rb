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

    it "tells each author with drafts waiting for them, but not the person watching the run", :aggregate_failures do
      teammate = member_of(workspace)
      draft.update!(approval_state: "waiting")
      theirs = create(:draft, workspace: workspace, user: teammate, approval_state: "waiting")
      allow(Agents::Orchestrator).to receive(:run) do
        record.update!(status: "succeeded", output: { "drafts" => [{ "draft_id" => draft.id }, { "draft_id" => theirs.id }] })
        record
      end
      described_class.perform_now(record.id)

      notices = Notification.where(notification_type: "agent_drafts_waiting")
      expect(notices.pluck(:user_id)).to eq([teammate.id])
      expect(notices.sole).to have_attributes(title: "Olli's agents wrote a post for you")
      expect(notices.sole.data).to include("link" => "/approvals")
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

  describe "a post from a weekly plan" do
    let(:plan) do
      AgentRun.create!(workspace: workspace, user: workspace.owner, agent: "planner", trigger: "schedule",
                       status: "succeeded", input: { "week_of" => "2026-12-21" }, output: { "ideas" => [] },
                       trace_id: "p", span_id: "p")
    end
    let(:posts) do
      Array.new(2) do |i|
        AgentRun.create!(workspace: workspace, user: workspace.owner, agent: "orchestrator", trigger: "schedule",
                         status: "queued", parent_run: plan, input: { "goal" => "Post #{i}", "platforms" => ["linkedin"] },
                         trace_id: "t#{i}", span_id: "s#{i}")
      end
    end

    before do
      allow(Agents::Orchestrator).to receive(:run) do |record:, **|
        writer = AgentRun.create!(workspace: workspace, user: workspace.owner, agent: "platform_writer",
                                  trigger: "agent", status: "succeeded", parent_run: record, trace_id: "w",
                                  span_id: SecureRandom.uuid)
        draft = create(:draft, workspace: workspace, user: workspace.owner, agent_run: writer, approval_state: "waiting")
        record.update!(status: "succeeded", output: { "drafts" => [{ "draft_id" => draft.id }] })
        record
      end
    end

    it "tells the author once, when the plan's last post is drafted", :aggregate_failures do
      expect { described_class.perform_now(posts.first.id) }.not_to change(Notification, :count)

      expect { described_class.perform_now(posts.last.id) }.to change(Notification, :count).by(1)
      expect(Notification.last).to have_attributes(user_id: workspace.owner.id, title: "Olli planned your week: 2 posts",
                                                   data: include("link" => "/approvals"))
      expect(plan.reload.output["notified_at"]).to be_present
      expect { described_class.perform_now(posts.last.id) }.not_to change(Notification, :count)
    end

    it "still tells the author when the last post was stopped before it started" do
      described_class.perform_now(posts.first.id)
      allow(Agents::Orchestrator).to receive(:run) do |record:, **|
        record.update!(status: "halted", error: "All agents are stopped.")
        raise Agents::Halted, "All agents are stopped."
      end

      expect { described_class.perform_now(posts.last.id) }.to change(Notification, :count).by(1)
      expect(Notification.last.title).to eq("Olli planned your week: one post")
    end
  end
end
