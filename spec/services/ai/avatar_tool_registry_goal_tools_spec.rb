# frozen_string_literal: true

require "rails_helper"

# The avatar's goal, streak and next-action tools (spec 13.2 rule 5, 13.3).
# They act only as the person talking to the avatar, and goal edits run
# directly and report what they did.
RSpec.describe Ai::AvatarToolRegistry, "#goal_tools" do
  include_context "with every module on"
  include_context "with an assistant chat"

  let(:workspace) { create(:workspace, time_zone: "America/New_York") }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:member) { member_of(workspace) }
  let(:user) { member }

  before { allow(PosthogService).to receive(:capture) }

  def run_tool(name, as: user, **args)
    described_class.registry_for(user: as, workspace: workspace, conversation: conversation, turn: turn).find(name).call(args)
  end

  it "registers the tools in the schema the MCP reads" do
    names = described_class.schema_definitions.map { |tool| tool.dig(:function, :name).to_s }
    expect(names).to include("get_my_goals", "create_my_goal", "update_my_goal", "get_my_streak", "get_my_next_actions")
    expect(described_class::SCHEMA_VERSION).to eq("3.10.0")
  end

  it "adds, lists, changes and removes the caller's own goals", :aggregate_failures do
    created = run_tool("create_my_goal", kind: "publish_posts", target: 2, period: "week")
    expect(created).to include(success: true, message: "Goal added: Publish 2 posts a week.")
    id = created.dig(:goal, :id)

    expect(run_tool("get_my_goals")[:goals].pluck(:id)).to eq([id])
    expect(run_tool("get_my_goals", as: admin)[:goals]).to be_empty

    expect(run_tool("update_my_goal", as: admin, goal_id: id, target: 9)).to include(success: false, error: "No goal of yours has that id.")
    expect(run_tool("update_my_goal", goal_id: id, target: 3)).to include(success: true, message: "Goal changed: Publish 3 posts a week.")
    expect(run_tool("update_my_goal", goal_id: id, archive: true)).to include(success: true)
    expect(run_tool("get_my_goals")[:goals]).to be_empty
  end

  it "refuses what the endpoint refuses" do
    expect(run_tool("create_my_goal", kind: "reach_impressions", target: 100, period: "week"))
      .to include(success: false, error: "Period must be month for an impressions goal")

    FeatureFlagOverride.create!(workspace_id: workspace.id, flag_name: "goals", enabled: false)
    expect(run_tool("get_my_streak")).to include(success: false, code: "module_disabled")
  end

  it "reads the caller's streak and next actions" do
    create(:calendar_event, workspace: workspace, user: member, status: :published, published_at: 1.hour.ago, scheduled_for: 1.hour.ago)
    create(:draft, workspace: workspace, user: member)

    expect(run_tool("get_my_streak").dig(:streak, :current_weeks)).to eq(1)
    expect(run_tool("get_my_streak", as: admin).dig(:streak, :current_weeks)).to eq(0)
    expect(run_tool("get_my_next_actions")[:next_actions].pluck(:id)).to include("schedule_draft")
  end
end
