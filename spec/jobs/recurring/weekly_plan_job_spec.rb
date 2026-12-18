# frozen_string_literal: true

require "rails_helper"

RSpec.describe Recurring::WeeklyPlanJob do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace, time_zone: "America/Chicago") }
  let(:author) { member_of(workspace) }
  let(:membership) { workspace.workspace_memberships.find_by(user_id: author.id) }
  # Monday 21 December 2026, 6:10 in Chicago.
  let(:monday_morning) { Time.utc(2026, 12, 21, 12, 10) }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    Agents::WeeklyPlan.update!(membership, "enabled" => true)
  end

  def plans = AgentRun.where(agent: "planner", user: author)

  it "queues the week's plan on Monday morning where the workspace is", :aggregate_failures do
    expect { described_class.perform_now(monday_morning) }.to have_enqueued_job(Agents::PlannerJob).once

    expect(plans.sole).to have_attributes(status: "queued", trigger: "schedule",
                                          input: include("week_of" => "2026-12-21", "author_id" => author.id))
  end

  it "queues one plan a week, however often it runs" do
    described_class.perform_now(monday_morning)
    described_class.perform_now(monday_morning + 1.hour)
    expect(plans.count).to eq(1)
  end

  it "tries again an hour later when the plan was stopped, but not when it failed", :aggregate_failures do
    described_class.perform_now(monday_morning)
    plans.sole.update!(status: "halted")
    described_class.perform_now(monday_morning + 1.hour)
    expect(plans.count).to eq(2)

    plans.order(:created_at).last.update!(status: "failed")
    described_class.perform_now(monday_morning + 2.hours)
    expect(plans.count).to eq(2)
  end

  it "waits for Monday morning where the workspace is", :aggregate_failures do
    described_class.perform_now(monday_morning - 1.hour) # 5:10 in Chicago
    described_class.perform_now(Time.utc(2026, 12, 22, 12, 10)) # Tuesday
    expect(plans).to be_empty
  end

  it "skips people who haven't turned it on, and workspaces where agents are off", :aggregate_failures do
    Agents::WeeklyPlan.update!(membership, "enabled" => false)
    described_class.perform_now(monday_morning)
    expect(plans).to be_empty

    Agents::WeeklyPlan.update!(membership, "enabled" => true)
    allow(FeatureFlagService).to receive(:enabled?).and_return(false)
    described_class.perform_now(monday_morning)
    expect(plans).to be_empty
  end
end
