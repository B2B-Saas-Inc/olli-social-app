# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Agent runs" do
  include ActiveJob::TestHelper

  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/agent_runs" }

  before { allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" } }

  def start(as:, **brief)
    post base, params: { brief: { goal: "Our Lisbon office opens", platforms: ["linkedin"] }.merge(brief) },
               headers: auth_headers_for(as), as: :json
  end

  it "queues an orchestrator run for the brief", :aggregate_failures do
    expect { start(as: member, sources: [{ url: "https://example.com/news" }]) }
      .to have_enqueued_job(Agents::OrchestratorJob)
    expect(response).to have_http_status(:accepted)
    run = AgentRun.sole
    expect(run).to have_attributes(agent: "orchestrator", status: "queued", user: member, trigger: "user")
    expect(run.input).to include("author_ids" => [member.id], "sources" => [{ "url" => "https://example.com/news" }])
  end

  describe "with an image for the posts" do
    it "keeps the choice on the run where the plan has Studio", :aggregate_failures do
      put_on_plan(workspace, "team")

      start(as: member, image: { mode: "freeform" })

      expect(response).to have_http_status(:accepted)
      expect(AgentRun.sole.input["image"]).to eq("mode" => "freeform")
    end

    it "is refused where the plan has no Studio", :aggregate_failures do
      expect { start(as: member, image: { mode: "freeform" }) }.not_to have_enqueued_job(Agents::OrchestratorJob)
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig("error", "code")).to eq("FEATURE_NOT_AVAILABLE")
    end
  end

  it "refuses a brief it can't use" do
    start(as: member, platforms: ["myspace"])
    expect(response.parsed_body.dig("error", "code")).to eq("INVALID_BRIEF")
  end

  it "lets only an admin have agents write as someone else", :aggregate_failures do
    start(as: member, author_ids: [admin.id])
    expect(response).to have_http_status(:forbidden)

    start(as: admin, author_ids: [member.id])
    expect(response).to have_http_status(:accepted)
  end

  it "says why when agents are stopped" do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name.start_with?("ai-agents") }
    start(as: member)
    expect(response.parsed_body.dig("error", "message")).to eq("All agents are stopped.")
  end

  it "shows a member their own runs, with the writer runs under them", :aggregate_failures do
    start(as: member)
    run = AgentRun.sole
    AgentRun.create!(workspace: workspace, parent_run: run, agent: "platform_writer", trigger: "agent",
                     status: "succeeded", input: { "platform" => "linkedin", "author_id" => member.id },
                     trace_id: "t", span_id: "s")
    start(as: admin)

    get base, headers: auth_headers_for(member)
    expect(response.parsed_body["data"].pluck("id")).to eq([run.id])

    get "#{base}/#{run.id}", headers: auth_headers_for(member)
    expect(response.parsed_body.dig("data", "attributes", "steps"))
      .to contain_exactly(include("agent" => "platform_writer", "platform" => "linkedin"))

    expect(response.parsed_body.dig("data", "attributes", "authors")).to eq(member.id => member.full_name)

    get "#{base}/#{AgentRun.where(user: admin).sole.id}", headers: auth_headers_for(member)
    expect(response).to have_http_status(:forbidden)
  end

  it "shows each saved draft's text as it is now, leaving out a deleted one" do
    start(as: member)
    run = AgentRun.sole
    kept = create(:draft, workspace: workspace, user: member, content: "Lisbon opens on 3 March.")
    gone = SecureRandom.uuid
    run.update!(status: "succeeded", output: { "drafts" => [{ "draft_id" => kept.id }, { "draft_id" => gone }] })

    get "#{base}/#{run.id}", headers: auth_headers_for(member)
    expect(response.parsed_body.dig("data", "attributes", "draft_texts")).to eq(kept.id => "Lisbon opens on 3 March.")
  end
end
