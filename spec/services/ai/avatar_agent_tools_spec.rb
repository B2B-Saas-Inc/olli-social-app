# frozen_string_literal: true

require "rails_helper"

# The avatar's tools for Olli's agents (phase 4): it hands LinkedIn and X posts
# to the orchestrator, reports runs, and proposes context notes for approval.
RSpec.describe Ai::AvatarAgentTools do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:user) { member_of(workspace) }
  let(:agents_on) { true }
  let(:jev) { FakeJev.new(noul: { "anchor" => 0.9 }) }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| agents_on && name == "ai-agents" }
    allow(Ai::Jev).to receive(:enabled?).and_return(true)
    allow(Ai::Jev::Client).to receive(:new).and_return(jev)
    allow(PosthogService).to receive(:capture)
    allow(PosthogPromptsService).to receive(:resolve).and_return("You are Olli.")
  end

  def registry(as: user)
    Ai::AvatarToolRegistry.registry_for(user: as, workspace: workspace)
  end

  def run_tool(name, as: user, **args)
    registry(as: as).find(name).call(args)
  end

  def write_posts(**args)
    run_tool(Ai::AvatarAgentTools::DELEGATE, goal: "We hit 1,000 customers today, two years after launch",
                                             platforms: ["linkedin"], **args)
  end

  describe "which tools the avatar has" do
    let(:names) { registry.names.map(&:to_s) }

    it "adds the agent tools where agents are on" do
      expect(names).to include("write_posts_with_agents", "get_agent_run", "propose_context_note", "generate_content")
    end

    context "with agents off" do
      let(:agents_on) { false }

      it "leaves the avatar as it was" do
        expect(names).not_to include("write_posts_with_agents", "get_agent_run", "propose_context_note")
      end
    end

    it "lists them in the schema the MCP reads" do
      schema = Ai::AvatarToolRegistry.schema_definitions.map { |tool| tool.dig(:function, :name).to_s }
      expect(schema).to include("write_posts_with_agents", "get_agent_run", "propose_context_note")
    end
  end

  describe "write_posts_with_agents" do
    it "queues an orchestrator run that writes as the user", :aggregate_failures do
      result = nil
      expect { result = write_posts(platforms: %w[linkedin twitter]) }.to have_enqueued_job(Agents::OrchestratorJob)

      run = AgentRun.sole
      expect(result).to include(success: true, status: "started", agent_run_id: run.id)
      expect(result[:message]).to include("LinkedIn and X")
      expect(run).to have_attributes(agent: "orchestrator", status: "queued", user: user, trigger: "user")
      expect(run.input).to include("author_ids" => [user.id], "platforms" => %w[linkedin twitter])
    end

    context "when the brief is only a topic" do
      let(:jev) { FakeJev.new(noul: { "anchor" => 0.1 }) }

      it "asks the user for a detail first, and goes ahead once they have none", :aggregate_failures do
        expect(write_posts(goal: "AI in marketing")).to eq(success: true, status: "needs_detail",
                                                           ask_user: Agents::BriefReadiness::QUESTION)
        expect(AgentRun.count).to eq(0)

        expect(write_posts(goal: "AI in marketing", no_more_detail: true)).to include(status: "started")
        expect(jev.requests.size).to eq(1)
      end

      it "doesn't ask when the user gave sources" do
        expect(write_posts(goal: "AI in marketing", sources: ["https://example.com/report"])).to include(status: "started")
      end
    end

    it "goes ahead without asking when Jev is unavailable" do
      allow(jev).to receive(:ask).and_raise(Ai::Jev::Unavailable, "down")
      expect(write_posts).to include(status: "started")
    end

    it "refuses a brief the agents can't use" do
      result = write_posts(platforms: ["facebook"])
      expect(result).to eq(success: false, error: "Agents can't write for facebook yet.")
    end

    it "keeps generate_content off the networks the agents cover", :aggregate_failures do
      expect(run_tool("generate_content", topic: "Our launch", platform: "linkedin"))
        .to eq(success: false, error: "Olli's writer agents write linkedin posts here: use write_posts_with_agents.")
      expect(run_tool("generate_content", topic: "Our launch")).to include(success: false)
    end
  end

  describe "get_agent_run" do
    let(:draft) { create(:draft, workspace: workspace, user: user, platform: "linkedin", content: "A thousand customers.") }
    let!(:run) do
      workspace.agent_runs.create!(
        user: user, agent: "orchestrator", trigger: "user", status: "succeeded", input: {},
        trace_id: SecureRandom.uuid, span_id: SecureRandom.uuid,
        output: { "summary" => "One LinkedIn draft.", "candidates" => ["never shown"],
                  "drafts" => [{ "draft_id" => draft.id, "platform" => "linkedin" }],
                  "needs_detail" => [{ "author_id" => user.id, "platform" => "twitter", "question" => "Which city?" }] }
      )
    end

    it "reports the user's latest run with its drafts as they are now", :aggregate_failures do
      draft.update!(content: "A thousand customers, edited.")
      result = run_tool("get_agent_run")

      expect(result).to include(success: true, agent_run_id: run.id, status: "succeeded", summary: "One LinkedIn draft.")
      expect(result[:drafts]).to eq([{ draft_id: draft.id, platform: "linkedin", content: "A thousand customers, edited." }])
      expect(result[:needs_detail]).to eq([{ "platform" => "twitter", "question" => "Which city?" }])
      expect(result.to_s).not_to include("never shown")
    end

    it "shows a person only their own runs" do
      expect(run_tool("get_agent_run", as: admin, run_id: run.id))
        .to eq(success: false, error: "No writer agents run of yours has that id.")
    end
  end

  describe "propose_context_note" do
    it "proposes the note for an admin to approve", :aggregate_failures do
      result = run_tool("propose_context_note", kind: "rule", body: "We never mention pricing in posts.")

      entry = ContextEntry.sole
      expect(result).to include(success: true, status: "proposed", note_id: entry.id)
      expect(entry).to have_attributes(kind: "rule", status: "proposed", created_by_agent: "avatar", source_type: "agent")
      expect(entry.agent_run).to have_attributes(agent: "avatar", user: user)
    end

    it "says so when Olli already knows it" do
      ContextStore.add(workspace: workspace, kind: "rule", body: "We never mention pricing in posts.", by: admin,
                       source_type: "user")
      expect(run_tool("propose_context_note", kind: "rule", body: "We never mention pricing in posts."))
        .to include(success: true, status: "already_known")
    end
  end

  describe "in a chat" do
    include_context "with every module on"

    let(:service) { Ai::AvatarService.new(workspace: workspace, user: user) }

    it "tells the avatar to interview and hand posts on only where agents are on", :aggregate_failures do
      expect(service.send(:build_system_prompt)).to include("write_posts_with_agents")

      allow(FeatureFlagService).to receive(:enabled?).and_return(false)
      expect(Ai::AvatarService.new(workspace: workspace, user: user).send(:build_system_prompt))
        .not_to include("write_posts_with_agents")
    end

    it "returns the runs a turn started, for their progress cards" do
      conversation = create(:ai_conversation, workspace: workspace, user: user)
      turn = conversation.ai_messages.create!(role: "user", content: "Post about our milestone")
      conversation.ai_messages.create!(
        role: "tool", tool_name: "write_posts_with_agents", tool_input: {},
        tool_result: { "success" => true, "value" => { "status" => "started", "agent_run_id" => "run-1" } }
      )
      conversation.ai_messages.create!(role: "tool", tool_name: "write_posts_with_agents", tool_input: {},
                                       tool_result: { "success" => true, "value" => { "status" => "needs_detail" } })
      reply = conversation.ai_messages.create!(role: "assistant", content: "The agents are drafting.")

      expect(service.send(:agent_run_ids, turn, reply)).to eq(["run-1"])
    end
  end
end
