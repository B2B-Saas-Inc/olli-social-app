# frozen_string_literal: true

require "rails_helper"

# Truncation: RubyPi runs each tool in a thread with its own database connection.
RSpec.describe Agents::Analytics, :truncation do
  let(:workspace) { create(:workspace) }
  let(:question) { "linkedin.question.ends_with_question" }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(UsageEnforcementService).to receive(:new)
      .and_return(instance_double(UsageEnforcementService, check_ai_request_quota!: true))
    allow(Ai::Jev).to receive(:enabled?).and_return(false)
    published_with_numbers(workspace, count: 6, likes: 30, content: "What do you think?")
    published_with_numbers(workspace, count: 6, likes: 10, content: "We shipped it.")
  end

  def analyse(*responses)
    allow(RubyPi::LLM).to receive(:model).and_return(FakeAgentProvider.new(*responses),
                                                     FakeAgentProvider.new(provider: :gemini))
    described_class.run(workspace: workspace, input: {}, trigger: "schedule")
  end

  def save(ids, body: "On LinkedIn, posts ending with a question got 50% more engagement (6 posts). End with one.")
    FakeAgentProvider.tool_call(:save_insight, { "title" => "Questions", "body" => body, "finding_ids" => ids })
  end

  it "saves an insight that cites its findings, for 30 days", :aggregate_failures do
    run = analyse(FakeAgentProvider.tool_call(:performance, {}), save([question]), FakeAgentProvider.text("Saved one."))

    insight = workspace.context_entries.sole
    expect(insight).to have_attributes(kind: "insight", status: "active", source_type: "agent", agent_run: run,
                                       source_ref: "analytics:#{question}")
    expect(insight.expires_at).to be_within(1.minute).of(30.days.from_now)
    expect(run).to have_attributes(status: "succeeded", output: { "summary" => "Saved one.", "saved" => [insight.id] })
  end

  it "refuses an insight that cites no real finding" do
    analyse(save(["linkedin.weekday.funday"]), save([]), FakeAgentProvider.text("Saved nothing."))
    expect(workspace.context_entries).to be_empty
  end

  it "replaces its last insight on the same finding" do
    analyse(save([question]), FakeAgentProvider.text("One."))
    analyse(save([question], body: "Questions at the end did better (6 posts). Ask one."), FakeAgentProvider.text("Two."))
    expect(workspace.context_entries.current.pluck(:body)).to eq(["Questions at the end did better (6 posts). Ask one."])
  end

  it "refuses an insight Jev finds the numbers do not support", :aggregate_failures do
    allow(Ai::Jev).to receive(:enabled?).and_return(true)
    jev = FakeJev.new(noul: { "supported" => 0.2, "actionable" => 0.9 })
    allow(Ai::Jev::Client).to receive(:new).and_return(jev)

    analyse(save([question], body: "Questions doubled our sales. Always ask one."), FakeAgentProvider.text("Tried."))

    expect(workspace.context_entries).to be_empty
    expect(jev.requests.first[:state][:findings].sole).to include("id" => question, "lift" => 0.5)
  end

  it "retires its own insight but not a person's", :aggregate_failures do
    own = ContextEntry.create!(workspace: workspace, kind: "insight", body: "Mondays work.", source_type: "agent")
    person = ContextEntry.create!(workspace: workspace, kind: "insight", body: "Fridays work.", source_type: "user")
    analyse(FakeAgentProvider.tool_call(:retire_insight, { "id" => own.id, "reason" => "No longer true." }),
            FakeAgentProvider.tool_call(:retire_insight, { "id" => person.id, "reason" => "No." }),
            FakeAgentProvider.text("Retired one."))

    expect(own.reload.status).to eq("retired")
    expect(person.reload.status).to eq("active")
  end

  it "knows when there is too little to go on" do
    expect(described_class.enough_data?(create(:workspace))).to be(false)
  end
end
