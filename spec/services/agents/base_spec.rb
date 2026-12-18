# frozen_string_literal: true

require "rails_helper"

RSpec.describe Agents::Base do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:agent_class) do
    Class.new(described_class) do
      self.agent_name = "tester"
      self.default_prompt = "You test things."

      def tools
        [RubyPi::Tool.define(name: :ping, description: "Answers pong", parameters: RubyPi::Schema.object) do |_args|
          { "pong" => true }
        end]
      end

      def parse_output(content)
        { "text" => content.to_s.upcase }
      end
    end
  end

  before do
    allow(FeatureFlagService).to receive(:enabled?) { |name, **| name == "ai-agents" }
    allow(UsageEnforcementService).to receive(:new)
      .and_return(instance_double(UsageEnforcementService, check_ai_request_quota!: true))
    allow(PosthogService).to receive(:enabled?).and_return(true)
  end

  def models(*providers)
    allow(RubyPi::LLM).to receive(:model).and_return(*providers)
  end

  def properties(name)
    enqueued_jobs.select { |job| job["job_class"] == "PosthogEventJob" }
                 .map { |job| ActiveJob::Arguments.deserialize(job["arguments"]).first }
                 .select { |args| args[:event] == name }
                 .map { |args| args[:properties].to_h.stringify_keys }
  end

  it "runs the agent, records the run and traces every step under it", :aggregate_failures do
    models(FakeAgentProvider.new(FakeAgentProvider.tool_call(:ping), FakeAgentProvider.text("done")),
           FakeAgentProvider.new(provider: :gemini))

    run = agent_class.run(workspace: workspace, user: user, input: { topic: "launch" }, trigger: "user")

    expect(run).to have_attributes(status: "succeeded", output: { "text" => "DONE" }, agent: "tester",
                                   input: { "topic" => "launch" }, input_tokens: 200, output_tokens: 40)
    expect(run.cost_usd).to be > 0

    generations = properties("$ai_generation")
    expect(generations.size).to eq(2)
    expect(generations).to all(include("agent" => "tester", "agent_run_id" => run.id,
                                       "$ai_trace_id" => run.trace_id, "$ai_parent_id" => run.span_id))
    tool_span = properties("$ai_span").find { |span| span["$ai_span_name"] == "tool:ping" }
    expect(tool_span).to include("$ai_parent_id" => run.span_id)
    run_span = properties("$ai_span").find { |span| span["$ai_span_name"] == "agent:tester" }
    expect(run_span).to include("$ai_span_id" => run.span_id, "$ai_parent_id" => run.trace_id)
    expect(properties("$ai_trace").first).to include("$ai_trace_id" => run.trace_id, "$ai_is_error" => false)
  end

  it "records nothing when agents are off for the workspace" do
    allow(FeatureFlagService).to receive(:enabled?).and_return(false)

    expect { agent_class.run(workspace: workspace, input: {}, trigger: "schedule") }.to raise_error(Agents::Halted)
    expect(AgentRun.count).to eq(0)
  end

  it "refuses to start when the workspace has spent today's allowance" do
    AgentRun.create!(workspace: workspace, agent: "tester", trigger: "user", trace_id: "t", span_id: "s",
                     cost_usd: 5, status: "succeeded")

    expect { agent_class.run(workspace: workspace, input: {}, trigger: "schedule") }
      .to raise_error(Agents::BudgetExceeded)
  end

  describe "an offline eval's replay" do
    it "runs with the version it is given, on Olli's budget rather than the workspace's", :aggregate_failures do
      agent_class.prompt_name = "agent_tester"
      AgentRun.create!(workspace: workspace, agent: "tester", trigger: "user", trace_id: "t", span_id: "s",
                       cost_usd: 5, status: "succeeded")
      primary = FakeAgentProvider.new(FakeAgentProvider.text("done"))
      models(primary, FakeAgentProvider.new(provider: :gemini))

      run = agent_class.run(workspace: workspace, input: {}, trigger: "eval",
                            prompt_override: { "template" => "Version 7 says hi.", "version" => 7 })

      expect(run).to have_attributes(status: "succeeded", trigger: "eval")
      expect(primary.calls.first.first[:content]).to eq("Version 7 says hi.")
      expect(AgentRun.spent_usd(since: 1.hour.ago, workspace: workspace)).to eq(5)
    end

    it "is the only run that may take a prompt override" do
      expect { agent_class.new(workspace: workspace, input: {}, trigger: "user", prompt_override: {}) }
        .to raise_error(ArgumentError)
    end
  end

  it "stops a run that reaches its own spending limit before the next model call" do
    agent_class.max_cost_usd = BigDecimal("0.0001")
    primary = FakeAgentProvider.new(FakeAgentProvider.tool_call(:ping), FakeAgentProvider.text("never"))
    models(primary, FakeAgentProvider.new(provider: :gemini))

    run = agent_class.run(workspace: workspace, input: {}, trigger: "schedule")

    expect(run.status).to eq("halted")
    expect(run.error).to include("spending limit")
    expect(primary.calls.size).to eq(1)
  end

  it "fails the run, without raising, when the model fails" do
    models(FakeAgentProvider.new(RubyPi::ApiError.new("down")),
           FakeAgentProvider.new(RubyPi::ApiError.new("also down"), provider: :gemini))

    run = agent_class.run(workspace: workspace, input: {}, trigger: "schedule")

    expect(run.status).to eq("failed")
    expect(run.error).to include("also down")
    expect(properties("$ai_trace").first).to include("$ai_is_error" => true)
  end

  context "when one agent hands work to another", :truncation do
    let(:child_class) do
      Class.new(described_class) do
        self.agent_name = "child"
        self.default_prompt = "You help."
      end
    end
    let(:parent_class) do
      child = child_class
      Class.new(described_class) do
        self.agent_name = "parent"
        self.default_prompt = "You delegate."
        define_method(:tools) do
          [delegate_tool(child, name: :ask_child, description: "Asks the child agent",
                                parameters: RubyPi::Schema.object(question: RubyPi::Schema.string("What to ask")))]
        end
      end
    end

    it "runs the child as a nested run in the same trace and counts its cost" do
      models(FakeAgentProvider.new(FakeAgentProvider.tool_call(:ask_child, { "question" => "why?" }),
                                   FakeAgentProvider.text("parent done")),
             FakeAgentProvider.new(provider: :gemini),
             FakeAgentProvider.new(FakeAgentProvider.text("because")),
             FakeAgentProvider.new(provider: :gemini))

      parent = parent_class.run(workspace: workspace, user: user, input: { goal: "explain" }, trigger: "user")
      child = parent.child_runs.sole

      expect(child).to have_attributes(agent: "child", trigger: "agent", status: "succeeded",
                                       trace_id: parent.trace_id, input: { "question" => "why?" },
                                       output: { "text" => "because" })
      expect(parent.cost_usd).to be > child.cost_usd
      child_span = properties("$ai_span").find { |span| span["$ai_span_name"] == "agent:child" }
      expect(child_span).to include("$ai_parent_id" => parent.span_id, "$ai_trace_id" => parent.trace_id)
      expect(properties("$ai_trace").size).to eq(1)
    end
  end
end
