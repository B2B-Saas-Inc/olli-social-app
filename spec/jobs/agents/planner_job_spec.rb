# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::PlannerJob do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:author) { member_of(workspace) }
  let(:membership) { workspace.workspace_memberships.find_by(user_id: author.id) }
  let(:record) do
    AgentRun.create!(workspace: workspace, user: author, agent: "planner", trigger: "schedule", status: "queued",
                     input: { "author_id" => author.id, "week_of" => "2026-12-21" }, trace_id: "t", span_id: "s")
  end
  let(:ideas) do
    [{ "platform" => "linkedin", "goal" => "What the survey told us", "angle" => "lesson", "reason" => "New.",
       "source_ids" => ["feed:1"], "sources" => [{ "url" => "https://example.com/survey" }] },
     { "platform" => "linkedin", "goal" => "Why Lisbon", "angle" => "story", "reason" => "Opens soon.",
       "source_ids" => [], "sources" => [] }]
  end

  before do
    create(:social_account, workspace: workspace, user: author, platform_name: "linkedin")
    Agents::WeeklyPlan.update!(membership, "enabled" => true, "posts" => 2)
    allow(Agents::Planner).to receive(:run) do |record:, **|
      record.update!(status: "succeeded", output: { "week_of" => "2026-12-21", "summary" => "Two.", "ideas" => ideas })
      record
    end
  end

  it "plans with the person's settings and queues one orchestrator run per post, a few minutes apart",
     :aggregate_failures do
    expect { described_class.perform_now(record.id) }.to have_enqueued_job(Agents::OrchestratorJob).exactly(2).times

    expect(Agents::Planner).to have_received(:run).with(hash_including(
                                                          input: hash_including("posts" => 2, "platforms" => ["linkedin"]),
                                                          trigger: "schedule", record: record
                                                        ))
    first, second = record.child_runs.order(:created_at).to_a
    expect(first).to have_attributes(agent: "orchestrator", trigger: "schedule", status: "queued", user: author)
    expect(first.input).to include("goal" => "What the survey told us", "platforms" => ["linkedin"],
                                   "author_ids" => [author.id], "sources" => [{ "url" => "https://example.com/survey" }],
                                   "angle" => start_with("lesson: "))
    expect(record.reload.output["ideas"].pluck("orchestrator_run_id")).to eq([first.id, second.id])
    starts = enqueued_jobs.select { |job| job[:job] == Agents::OrchestratorJob }.pluck(:at)
    expect(starts.first).to be_nil
    expect(starts.last).to be_within(5).of(3.minutes.from_now.to_f)
  end

  it "skips the week when the person has as many agent posts waiting as it would add", :aggregate_failures do
    writer = AgentRun.create!(workspace: workspace, user: author, agent: "platform_writer", trigger: "agent",
                              status: "succeeded", trace_id: "t", span_id: "w")
    create_list(:draft, 2, workspace: workspace, user: author, agent_run: writer, approval_state: "waiting")

    described_class.perform_now(record.id)

    expect(Agents::Planner).not_to have_received(:run)
    expect(record.reload).to have_attributes(status: "succeeded")
    expect(record.output["skipped"]).to include("2 posts from Olli waiting")
  end

  it "skips the week when the person has no account to post to" do
    SocialAccount.where(user: author).delete_all
    described_class.perform_now(record.id)
    expect(record.reload.output["skipped"]).to start_with("Connect your own LinkedIn")
  end

  it "does nothing for a run that isn't queued" do
    record.update!(status: "running")
    described_class.perform_now(record.id)
    expect(Agents::Planner).not_to have_received(:run)
  end
end
