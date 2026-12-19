# frozen_string_literal: true

require "rails_helper"

# Truncation: RubyPi runs each tool in a thread with its own database connection.
RSpec.describe Agents::PlatformWriter, :truncation do
  let(:workspace) { create(:workspace, settings: { "brand_block_list" => ["synergy"] }) }
  let(:author) { workspace.owner }
  let(:jev) { FakeJev.new }
  let(:input) do
    { "platform" => "linkedin", "author_id" => author.id, "goal" => "Our Lisbon office opens on 3 March",
      "angle" => "news", "sources" => [], "notes" => "## Rules (always follow these)\n- No emojis." }
  end

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(UsageEnforcementService).to receive(:new)
      .and_return(instance_double(UsageEnforcementService, check_ai_request_quota!: true))
    allow(Ai::Jev).to receive(:enabled?).and_return(true)
    allow(Ai::Jev::Client).to receive(:new).and_return(jev)
  end

  def write(*responses)
    allow(RubyPi::LLM).to receive(:model).and_return(FakeAgentProvider.new(*responses),
                                                     FakeAgentProvider.new(provider: :gemini))
    described_class.run(workspace: workspace, input: input, trigger: "agent")
  end

  def submit(*candidates) = FakeAgentProvider.tool_call(:submit_candidates, { "candidates" => candidates })

  it "keeps the passing candidates, best first, with their scores", :aggregate_failures do
    jev = FakeJev.new(score: { "specific_0" => 0.4, "specific_1" => 2.0 })
    allow(Ai::Jev::Client).to receive(:new).and_return(jev)
    run = write(submit("We open in Lisbon on 3 March.", "Lisbon, 3 March: our new office opens."),
                FakeAgentProvider.text("Two posts."))

    expect(run.status).to eq("succeeded")
    texts = run.output["candidates"].pluck("text")
    expect(texts).to eq(["Lisbon, 3 March: our new office opens.", "We open in Lisbon on 3 March."])
    expect(run.output).to include("ranked_by" => "jev", "rejected" => 0)
    expect(run.output["candidates"].first["scores"]).to include("specific" => 2.0)
  end

  it "drops a candidate that fails a code check or a Jev gate, and lets the model repair once", :aggregate_failures do
    invented = ->(state, i) { state["candidates"][i].include?("40") ? 0.9 : 0.1 }
    jev = FakeJev.new(noul: { "invented" => invented })
    allow(Ai::Jev::Client).to receive(:new).and_return(jev)
    provider = FakeAgentProvider.new(submit("Pure synergy in Lisbon.", "Opening in Lisbon with 40 new hires."),
                                     submit("We open in Lisbon on 3 March."),
                                     submit("Another go."),
                                     FakeAgentProvider.text("Done."))
    allow(RubyPi::LLM).to receive(:model).and_return(provider, FakeAgentProvider.new(provider: :gemini))
    run = described_class.run(workspace: workspace, input: input, trigger: "agent")

    expect(run.output["candidates"].pluck("text")).to eq(["We open in Lisbon on 3 March."])
    expect(run.output).to include("rejected" => 2, "submissions" => 3)
    feedback = provider.calls[1].last[:content]
    expect(feedback).to include("blocked words: synergy").and include("not in the brief, the sources, the notes")
    expect(provider.calls[3].last[:content]).to include("used your 2 submissions")
  end

  it "keeps candidates in order, unjudged, when Jev is unavailable" do
    allow(Ai::Jev).to receive(:enabled?).and_return(false)
    run = write(submit("First.", "Second."), FakeAgentProvider.text("Done."))
    expect(run.output).to include("ranked_by" => "order", "candidates" => [{ "text" => "First.", "passed" => true,
                                                                             "problems" => [] },
                                                                           { "text" => "Second.", "passed" => true,
                                                                             "problems" => [] }])
  end

  it "asks for a missing detail instead of inventing it" do
    run = write(FakeAgentProvider.tool_call(:ask_for_detail, { "question" => "How many people work in Lisbon?" }),
                FakeAgentProvider.text("Need the headcount."))
    expect(run.output).to include("needs_detail" => "How many people work in Lisbon?", "candidates" => [])
  end

  it "fails when no candidate passes, saying what most of them got wrong" do
    run = write(submit("Read https://made-up.example/x", "See https://made-up.example/y"), FakeAgentProvider.text("Done."))
    expect(run).to have_attributes(
      status: "failed", error: "No LinkedIn draft passed its checks. Most failed because: Links you weren't given."
    )
  end

  it "asks for a source when a brief without one leaves every draft inventing facts", :aggregate_failures do
    allow(Ai::Jev::Client).to receive(:new).and_return(FakeJev.new(noul: { "invented" => 0.9 }))
    run = write(submit("Teams will cut demand spend by 40%."), submit("Acme already did."), FakeAgentProvider.text("Done."))

    expect(run.status).to eq("succeeded")
    expect(run.output["needs_detail"]).to start_with("Each LinkedIn draft needed a fact, number or example")
    expect(run.output["candidates"]).to eq([])
  end

  it "fails as before when the brief had sources and the drafts still invented facts" do
    input["sources"] = [{ "text" => "We open in Lisbon." }]
    allow(Ai::Jev::Client).to receive(:new).and_return(FakeJev.new(noul: { "invented" => 0.9 }))
    run = write(submit("We hired 40 people."), submit("We hired 50."), FakeAgentProvider.text("Done."))
    expect(run.error).to start_with("No LinkedIn draft passed its checks. Most failed because: It states a fact")
  end

  it "tells the writer to stay with the author's view when the brief has no sources" do
    provider = FakeAgentProvider.new(submit("We open in Lisbon on 3 March."), FakeAgentProvider.text("Done."))
    allow(RubyPi::LLM).to receive(:model).and_return(provider, FakeAgentProvider.new(provider: :gemini))
    described_class.run(workspace: workspace, input: input, trigger: "agent")
    expect(provider.calls.first.to_s).to include("Write from the author's own view")
  end

  it "shows Jev the whole brief, the author and the company" do
    jev = FakeJev.new
    allow(Ai::Jev::Client).to receive(:new).and_return(jev)
    write(submit("We open in Lisbon on 3 March."), FakeAgentProvider.text("Done."))
    expect(jev.requests.first[:state]).to include("direction" => "", "author" => author.full_name,
                                                  "company" => workspace.name)
  end
end
