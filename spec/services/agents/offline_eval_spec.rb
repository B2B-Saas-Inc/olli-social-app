# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::OfflineEval do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:author) { workspace.owner }
  let(:name) { "agent_writer_linkedin" }
  let(:jev) { FakeJev.new(noul: { "a_first" => 0.7, "b_first" => 0.3 }) }
  let(:versions) { { 2 => "Baseline prompt", 3 => "New prompt" } }

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |flag, **| flag == "ai-agents" }
    allow(Ai::Jev).to receive(:enabled?).and_return(true)
    allow(Ai::Jev::Client).to receive(:new).and_return(jev)
    allow(PosthogPromptsService).to receive(:version) do |_name, number|
      versions[number] && { "template" => versions[number], "version" => number }
    end
    allow(PosthogPromptsService).to receive(:released).and_return("template" => "New prompt", "version" => 3)
  end

  def past_brief(goal, platform: "linkedin")
    AgentRun.create!(workspace: workspace, agent: "platform_writer", trigger: "agent", status: "succeeded",
                     trace_id: "t", span_id: SecureRandom.uuid,
                     input: { "platform" => platform, "author_id" => author.id, "goal" => goal })
  end

  # Replays answer per prompt version: +outputs+ maps a version to the
  # writer's output for every brief.
  def replays(outputs, cost: 0.05)
    allow(Agents::PlatformWriter).to receive(:run) do |workspace:, input:, prompt_override:, **|
      output = outputs.fetch(prompt_override["version"])
      AgentRun.create!(workspace: workspace, agent: "platform_writer", trigger: "eval", trace_id: "e",
                       span_id: SecureRandom.uuid, input: input, cost_usd: cost,
                       status: output ? "succeeded" : "failed", output: output || {})
    end
  end

  def wrote(text, rank) = { "candidates" => [{ "text" => text, "rank" => rank }], "rejected" => 0 }

  def eval_of(version: 3, baseline: 2)
    PromptEval.create!(prompt_name: name, version: version, baseline_version: baseline)
  end

  describe ".start" do
    before { PromptEval.create!(prompt_name: name, version: 2, status: "accepted", accepted_at: Time.current) }

    it "evaluates the released version against the one in use", :aggregate_failures do
      record = nil
      expect { record = described_class.start(prompt_name: name) }
        .to have_enqueued_job(Agents::PromptEvalJob)
      expect(record).to have_attributes(version: 3, baseline_version: 2, status: "running")
      expect(described_class.start(prompt_name: name)).to eq(record)
    end

    it "evaluates a first release against the code's default" do
      PromptEval.delete_all
      expect(described_class.start(prompt_name: name)).to have_attributes(version: 3, baseline_version: nil)
    end

    it "refuses prompts it doesn't cover, and running without Jev", :aggregate_failures do
      expect { described_class.start(prompt_name: "agent_orchestrator") }.to raise_error(described_class::Error)
      allow(Ai::Jev).to receive(:enabled?).and_return(false)
      expect { described_class.start(prompt_name: name) }.to raise_error(described_class::Error, /Jev/)
    end
  end

  it "replays recent briefs with both versions and passes a version that writes as well", :aggregate_failures do
    5.times { |i| past_brief("Goal #{i}") }
    past_brief("Goal 0") # the same brief again counts once
    past_brief("An X post", platform: "twitter")
    replays({ 2 => wrote("Old post", 0.6), 3 => wrote("New post", 0.65) })
    record = eval_of

    described_class.new(record).call

    expect(record.reload.status).to eq("passed")
    expect(record.cases.size).to eq(5)
    expect(record.cases.first).to include("preference" => 0.7)
    expect(record.cases.first["candidate"]).to include("kept" => 1, "best_rank" => 0.65, "best" => "New post")
    expect(record.summary).to include("passed" => true, "cases" => 5)
    expect(record.cost_usd).to be > 0.5
    expect(jev.requests.first[:state]).to include("a" => "New post", "b" => "Old post")
    expect(Agents::PlatformWriter).to have_received(:run)
      .with(hash_including(trigger: "eval", prompt_override: { "template" => "New prompt", "version" => 3 }))
      .exactly(5).times
  end

  it "fails a version that writes nothing where the one in use did" do
    5.times { |i| past_brief("Goal #{i}") }
    replays({ 2 => wrote("Old post", 0.6), 3 => nil })
    record = eval_of

    described_class.new(record).call

    expect(record.reload).to have_attributes(status: "failed")
    expect(record.summary["reasons"]).to include("It failed 5 briefs; the version in use failed 0.")
    expect(record.cases.first["preference"]).to eq(0.0)
  end

  it "fails for want of briefs, and skips briefs whose workspace turned agents off", :aggregate_failures do
    2.times { |i| past_brief("Goal #{i}") }
    replays({ 2 => wrote("Old", 0.6), 3 => wrote("New", 0.6) })
    record = eval_of

    described_class.new(record).call
    expect(record.reload.summary["reasons"].first).to start_with("Only 2 past briefs")

    allow(FeatureFlagService).to receive(:enabled?).and_return(false)
    expect(described_class.new(eval_of(version: 4)).source_runs).to be_empty
  end

  it "replays with the code's default when the version in use is the default" do
    5.times { |i| past_brief("Goal #{i}") }
    replays({ nil => wrote("Default post", 0.6), 3 => wrote("New post", 0.6) })
    described_class.new(eval_of(baseline: nil)).call
    expect(Agents::PlatformWriter).to have_received(:run)
      .with(hash_including(prompt_override: { "template" => nil, "version" => nil })).exactly(5).times
  end

  it "stops at its spending limit" do
    stub_const("ENV", ENV.to_h.merge("AGENTS_EVAL_MAX_USD" => "0.15"))
    5.times { |i| past_brief("Goal #{i}") }
    replays({ 2 => wrote("Old", 0.6), 3 => wrote("New", 0.6) }, cost: 0.1)
    record = eval_of

    described_class.new(record).call

    expect(record.reload).to have_attributes(status: "errored", error: /\$0.15 limit/)
    expect(record.cases.size).to eq(1)
  end
end
