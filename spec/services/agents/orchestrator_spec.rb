# frozen_string_literal: true

require "rails_helper"

# Truncation: RubyPi runs each tool in a thread with its own database connection.
RSpec.describe Agents::Orchestrator, :truncation do
  let(:workspace) { create(:workspace) }
  let(:author) { workspace.owner }
  let(:brief) { { "goal" => "Our Lisbon office opens", "platforms" => %w[linkedin twitter], "author_ids" => [author.id] } }
  let(:writer_inputs) { [] }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(UsageEnforcementService).to receive(:new)
      .and_return(instance_double(UsageEnforcementService, check_ai_request_quota!: true))
    allow(Ai::Jev).to receive(:enabled?).and_return(false)
    allow(Agents::PlatformWriter).to receive(:run) do |input:, parent:, **|
      writer_inputs << input
      writer_run(input, parent)
    end
  end

  def writer_run(input, parent)
    output = if input["platform"] == "twitter"
               { "needs_detail" => "When does it open?", "candidates" => [] }
             else
               { "candidates" => [{ "text" => "Lisbon opens.", "rank" => 0.8 }, { "text" => "Hello Lisbon." }] }
             end
    AgentRun.create!(workspace: workspace, parent_run: parent.run_record, agent: "platform_writer", trigger: "agent",
                     status: "succeeded", input: input, output: output, trace_id: "t", span_id: SecureRandom.uuid,
                     cost_usd: BigDecimal("0.01"))
  end

  def write(args) = FakeAgentProvider.tool_call(:write_post, args)

  def orchestrate(*responses)
    allow(RubyPi::LLM).to receive(:model).and_return(FakeAgentProvider.new(*responses),
                                                     FakeAgentProvider.new(provider: :gemini))
    described_class.run(workspace: workspace, user: author, input: brief, trigger: "user")
  end

  it "saves the best candidate as a draft that records its writer run", :aggregate_failures do
    run = orchestrate(write("author_id" => author.id, "platform" => "linkedin", "angle" => "news", "cta" => "none"),
                      write("author_id" => author.id, "platform" => "twitter", "angle" => "opinion"),
                      FakeAgentProvider.text("One draft; X needs the opening date."))

    draft = workspace.drafts.sole
    expect(draft).to have_attributes(content: "Lisbon opens.", platform: "linkedin", user: author, approval_state: "waiting",
                                     agent_run: run.child_runs.find_by("input->>'platform' = 'linkedin'"))
    expect(run.output["drafts"]).to contain_exactly(include("draft_id" => draft.id, "platform" => "linkedin"))
    expect(run.output["needs_detail"]).to eq([{ "author_id" => author.id, "platform" => "twitter",
                                                "question" => "When does it open?" }])
    expect(run.output["missing"]).to be_empty
    expect(run.cost_usd).to be >= BigDecimal("0.02")
  end

  it "has the image the brief asks for made once the writers are done, and reports how it went", :aggregate_failures do
    brief["image"] = { "mode" => "freeform" }
    images = instance_double(Agents::PostImages)
    allow(Agents::PostImages).to receive(:new).and_return(images)
    allow(images).to receive(:call) do |rows|
      rows.each { |row| row["asset_id"] = "asset-1" }
      { "mode" => "freeform", "status" => "added" }
    end

    run = orchestrate(write("author_id" => author.id, "platform" => "linkedin", "angle" => "news"), FakeAgentProvider.text("Done."))

    expect(run.output["image"]).to eq("mode" => "freeform", "status" => "added")
    expect(run.output["drafts"]).to contain_exactly(include("platform" => "linkedin", "asset_id" => "asset-1"))
    expect(workspace.drafts.sole.approval_state).to eq("waiting")
  end

  it "saves a plain draft, waiting for no one, where agents may only draft" do
    workspace.update!(settings: workspace.settings.to_h.merge("agents" => { "autonomy" => "draft_only" }))
    orchestrate(write("author_id" => author.id, "platform" => "linkedin", "angle" => "news"), FakeAgentProvider.text("Done."))
    expect(workspace.drafts.sole.approval_state).to eq("none")
  end

  it "hands the writer the goal and the workspace's notes for that author", :aggregate_failures do
    ContextEntry.create!(workspace: workspace, kind: "rule", body: "Never use emojis.", source_type: "user")
    orchestrate(write("author_id" => author.id, "platform" => "linkedin", "angle" => "story"),
                FakeAgentProvider.text("Done."))

    expect(writer_inputs.sole).to include("goal" => "Our Lisbon office opens", "angle" => "story",
                                          "platform" => "linkedin")
    expect(writer_inputs.sole["notes"]).to include("Never use emojis.")
  end

  it "refuses parameters that don't match the brief, and reports what is left", :aggregate_failures do
    stranger = create(:user)
    run = orchestrate(write("author_id" => stranger.id, "platform" => "linkedin", "angle" => "news"),
                      FakeAgentProvider.text("Could not."))

    expect(writer_inputs).to be_empty
    expect(run.output["missing"].size).to eq(2)
  end

  it "writes no pair twice" do
    args = { "author_id" => author.id, "platform" => "linkedin", "angle" => "news" }
    orchestrate(write(args), write(args), FakeAgentProvider.text("Done."))
    expect(workspace.drafts.count).to eq(1)
  end

  it "gives an agent's draft no points for writing it" do
    orchestrate(write("author_id" => author.id, "platform" => "linkedin", "angle" => "news"),
                FakeAgentProvider.text("Done."))
    expect(PointEntry.where(kind: "draft_created")).to be_empty
  end
end
