# frozen_string_literal: true

require "rails_helper"

# Truncation: RubyPi runs each tool in a thread with its own database connection.
RSpec.describe Agents::ContextSteward, :truncation do
  let(:workspace) { create(:workspace) }
  let(:author) { workspace.owner }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(UsageEnforcementService).to receive(:new)
      .and_return(instance_double(UsageEnforcementService, check_ai_request_quota!: true))
    allow(Ai::Jev).to receive(:enabled?).and_return(false)
    3.times do |i|
      WritingSample.create!(workspace: workspace, user: author, title: "Sample #{i}", content: "Short line #{i}. Done.")
    end
  end

  def steward(*responses)
    allow(RubyPi::LLM).to receive(:model).and_return(FakeAgentProvider.new(*responses),
                                                     FakeAgentProvider.new(provider: :gemini))
    described_class.run(workspace: workspace, input: { "author_ids" => [author.id] }, trigger: "schedule")
  end

  it "saves a voice card written from the author's posts", :aggregate_failures do
    run = steward(
      FakeAgentProvider.tool_call(:author_posts, { "author_id" => author.id }),
      FakeAgentProvider.tool_call(:save_voice_card, { "author_id" => author.id, "body" => "Opens with the point." }),
      FakeAgentProvider.text("Saved one card.")
    )

    expect(run).to have_attributes(status: "succeeded", output: { "summary" => "Saved one card." })
    card = workspace.context_entries.sole
    expect(card).to have_attributes(kind: "voice", author: author, status: "active", agent_run: run,
                                    source_ref: "voice_card")
  end

  it "proposes a fact only with evidence, and holds it for approval", :aggregate_failures do
    run = steward(
      FakeAgentProvider.tool_call(:propose_entry, { "kind" => "fact", "title" => "Teams", "body" => "400 teams",
                                                    "evidence" => "" }),
      FakeAgentProvider.tool_call(:propose_entry, { "kind" => "fact", "title" => "Teams", "body" => "400 teams",
                                                    "evidence" => "We now serve 400 teams across Europe." }),
      FakeAgentProvider.text("Proposed one fact.")
    )

    expect(run.status).to eq("succeeded")
    expect(workspace.context_entries.sole).to have_attributes(kind: "fact", status: "proposed")
  end

  it "leaves a voice card the author edited by hand" do
    ContextStore.add(workspace: workspace, kind: "voice", body: "Mine.", author: author, source_type: "user",
                     source_ref: "voice_card", by: author)
    steward(
      FakeAgentProvider.tool_call(:save_voice_card, { "author_id" => author.id, "body" => "Theirs." }),
      FakeAgentProvider.text("Left it.")
    )
    expect(workspace.context_entries.current.pluck(:body)).to eq(["Mine."])
  end

  it "cannot retire a note that comes from settings" do
    setting = ContextStore.add(workspace: workspace, kind: "rule", body: "Be plain.", by: :system,
                               source_type: "setting", source_ref: "settings.ai_instructions")
    steward(
      FakeAgentProvider.tool_call(:retire_entry, { "id" => setting.id, "reason" => "old" }),
      FakeAgentProvider.text("Could not.")
    )
    expect(setting.reload.status).to eq("active")
  end
end
