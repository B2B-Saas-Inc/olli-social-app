# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::PromptGate do
  let(:name) { "agent_writer_linkedin" }
  let(:released) { { "template" => "v3 text", "version" => 3 } }

  def evaluated(version, status, at: Time.current)
    PromptEval.create!(prompt_name: name, version: version, status: status, finished_at: at,
                       accepted_at: status == "accepted" ? at : nil)
  end

  def serve(given = released)
    described_class.serve(name, given) { |version| { "template" => "v#{version} text", "version" => version } }
  end

  it "covers the writer prompts only" do
    expect(described_class.prompt_names).to eq(%w[linkedin twitter facebook instagram threads bluesky].map { "agent_writer_#{it}" })
  end

  it "holds back a writer prompt version that has never been evaluated, and leaves other prompts alone" do
    expect(serve).to be_nil
    expect(described_class.serve("agent_orchestrator", released) { raise "not asked" }).to eq(released)
  end

  it "serves a released version once it is approved" do
    evaluated(3, "passed")
    expect(serve).to eq(released)
  end

  it "keeps the version approved most recently while the released one is untested or failed", :aggregate_failures do
    evaluated(1, "accepted", at: 3.days.ago)
    evaluated(2, "passed", at: 1.day.ago)
    evaluated(3, "running")
    expect(serve).to eq("template" => "v2 text", "version" => 2)

    PromptEval.find_by(version: 3).update!(status: "failed")
    expect(serve).to eq("template" => "v2 text", "version" => 2)
  end

  it "falls back to the code's default when no version was ever approved" do
    evaluated(3, "running")
    expect(serve).to be_nil
  end

  describe "in PosthogPromptsService" do
    before do
      allow(PosthogPromptsService).to receive(:fetch) do |_name, version: nil|
        version ? { "template" => "v#{version} text", "version" => version } : released
      end
    end

    it "gives the writers the approved version and names it on the trace", :aggregate_failures do
      evaluated(2, "passed")
      trace = Ai::Observability::Trace.new(feature: "test", trace_id: "t")
      Ai::Observability::Current.trace = trace
      expect(PosthogPromptsService.managed(name)).to eq("v2 text")
      expect(trace.prompt).to eq(name: name, version: 2)
      expect(PosthogPromptsService.released(name)).to eq(released)
    ensure
      Ai::Observability::Current.trace = nil
    end
  end
end
