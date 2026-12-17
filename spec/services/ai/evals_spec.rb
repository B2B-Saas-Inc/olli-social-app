# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::Evals do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:trace) do
    Ai::Observability.build_trace(user: user, workspace: workspace, feature: "agent:writer")
                     .child(span_id: "run-span", agent: "writer", agent_run_id: "run-1")
  end
  let(:answer) do
    Ai::Jev::Answer.new(id: "invented_fact", type: "noul", value: 0.8, confidence: nil, probabilities: {})
  end

  before { allow(PosthogService).to receive(:enabled?).and_return(true) }

  def events(name)
    enqueued_jobs.select { |job| job["job_class"] == "PosthogEventJob" }
                 .map { |job| ActiveJob::Arguments.deserialize(job["arguments"]).first }
                 .select { |args| args[:event] == name }
                 .map { |args| args[:properties].to_h.stringify_keys }
  end

  it "records each check as an event and the suite as a span in the run" do
    checks = [
      Ai::Evals::Check.code(:length, passed: true, value: 280),
      Ai::Evals::Check.jev(:invented_fact, answer, pass_if: ->(a) { a.value < 0.3 }),
      Ai::Evals::Check.skipped(:voice_match)
    ]

    recorded = described_class.record(suite: "writer_linkedin", subject: "candidate-1", checks: checks, trace: trace)

    expect(described_class.passed?(recorded)).to be(false)
    expect(events("agent_eval")).to contain_exactly(
      include("check" => "length", "kind" => "code", "passed" => true, "value" => 280, "suite" => "writer_linkedin",
              "agent" => "writer", "agent_run_id" => "run-1", "$ai_trace_id" => trace.trace_id),
      include("check" => "invented_fact", "kind" => "jev", "passed" => false, "value" => 0.8),
      include("check" => "voice_match", "skipped" => true)
    )
    expect(events("$ai_span").first).to include("$ai_span_name" => "eval:writer_linkedin",
                                                "$ai_parent_id" => "run-span")
  end

  it "passes when no check that ran failed" do
    expect(described_class.passed?([Ai::Evals::Check.code(:x, passed: true), Ai::Evals::Check.skipped(:y)]))
      .to be(true)
  end
end
