# frozen_string_literal: true

require "rails_helper"

# A person's own weekly plan: settings, the networks they can use, and their
# latest plan with how far each post has got.
RSpec.describe "Weekly plan" do
  include_context "with every module on"
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:author) { member_of(workspace) }
  let(:membership) { workspace.workspace_memberships.find_by(user_id: author.id) }
  let(:url) { "/v1/workspaces/#{workspace.slug}/weekly_plan" }
  let(:data) { response.parsed_body["data"] }

  before { create(:social_account, workspace: workspace, user: author, platform_name: "linkedin") }

  it "shows the person's settings and the networks they can turn on", :aggregate_failures do
    get url, headers: auth_headers_for(author)

    expect(response).to have_http_status(:ok)
    expect(data).to include("settings" => { "enabled" => false, "posts" => 2, "platforms" => [] },
                            "available_platforms" => ["linkedin"], "plan" => nil, "can_start" => false)
    expect(Time.zone.parse(data["next_plan_at"])).to be_monday
  end

  it "changes only the person's own settings", :aggregate_failures do
    patch url, params: { enabled: true, posts: 3, platforms: ["linkedin"] }, headers: auth_headers_for(author)

    expect(response).to have_http_status(:ok)
    expect(data["settings"]).to eq("enabled" => true, "posts" => 3, "platforms" => ["linkedin"])
    expect(Agents::WeeklyPlan.settings(workspace.owner.workspace_memberships.sole)["enabled"]).to be(false)
  end

  it "refuses settings it can't use" do
    patch url, params: { posts: 12 }, headers: auth_headers_for(author)
    expect(response.parsed_body.dig("error", "code")).to eq("INVALID_SETTINGS")
  end

  it "plans this week now, once", :aggregate_failures do
    Agents::WeeklyPlan.update!(membership, "enabled" => true)

    expect { post "#{url}/start", headers: auth_headers_for(author) }.to have_enqueued_job(Agents::PlannerJob)
    expect(response).to have_http_status(:accepted)
    expect(data["plan"]).to include("status" => "queued", "posts" => [])
    expect(AgentRun.where(agent: "planner").sole).to have_attributes(user: author, trigger: "user")

    post "#{url}/start", headers: auth_headers_for(author)
    expect(response.parsed_body.dig("error", "message")).to eq("This week already has a plan.")
  end

  # A plan with one post drafted and waiting, and one whose writer asked a question.
  def plan_with_two_posts
    plan = AgentRun.create!(workspace: workspace, user: author, agent: "planner", trigger: "schedule",
                            status: "succeeded", input: { "week_of" => "2026-12-21" }, trace_id: "p", span_id: "p")
    written = AgentRun.create!(workspace: workspace, user: author, agent: "orchestrator", trigger: "schedule",
                               status: "succeeded", parent_run: plan, trace_id: "o", span_id: "o1")
    asking = AgentRun.create!(workspace: workspace, user: author, agent: "orchestrator", trigger: "schedule",
                              status: "succeeded", parent_run: plan, trace_id: "o", span_id: "o2",
                              output: { "drafts" => [], "needs_detail" => [{ "question" => "When does it open?" }] })
    writer = AgentRun.create!(workspace: workspace, user: author, agent: "platform_writer", trigger: "agent",
                              status: "succeeded", parent_run: written, trace_id: "o", span_id: "w")
    draft = create(:draft, workspace: workspace, user: author, agent_run: writer, approval_state: "waiting")
    written.update!(output: { "drafts" => [{ "draft_id" => draft.id }] })
    plan.update!(output: { "week_of" => "2026-12-21", "summary" => "Two posts.", "ideas" => [
                   { "platform" => "linkedin", "goal" => "The survey", "angle" => "lesson", "reason" => "New.",
                     "orchestrator_run_id" => written.id },
                   { "platform" => "linkedin", "goal" => "Lisbon", "angle" => "story", "reason" => "Soon.",
                     "orchestrator_run_id" => asking.id }
                 ] })
    draft
  end

  it "shows each planned post with its draft's state", :aggregate_failures do
    draft = plan_with_two_posts

    get url, headers: auth_headers_for(author)

    expect(data["plan"]).to include("summary" => "Two posts.", "week_of" => "2026-12-21")
    expect(data["plan"]["posts"]).to match([include("goal" => "The survey", "state" => "waiting", "draft_id" => draft.id),
                                            include("goal" => "Lisbon", "state" => "needs_detail",
                                                    "question" => "When does it open?")])
  end

  it "never shows someone else's plan" do
    AgentRun.create!(workspace: workspace, user: workspace.owner, agent: "planner", trigger: "schedule",
                     status: "succeeded", input: { "week_of" => "2026-12-21" }, trace_id: "p", span_id: "p")
    get url, headers: auth_headers_for(author)
    expect(data["plan"]).to be_nil
  end
end
