# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::Observability do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:breaker) { instance_double(CircuitBreaker).tap { |cb| allow(cb).to receive(:call).and_yield } }
  let(:openai_url) { %r{api\.openai\.com/v1/responses} }
  let(:reply) do
    {
      model: "gpt-6-luna-2026-10-01",
      status: "completed",
      output: [{ type: "message", content: [{ type: "output_text", text: "Hello" }] }],
      usage: { input_tokens: 12, output_tokens: 5, input_tokens_details: { cached_tokens: 4 } }
    }
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("OPENAI_API_KEY").and_return("test-openai-key")
    allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return("test-anthropic-key")
    allow(Rails.application.config).to receive(:circuit_breakers)
      .and_return({ openai: breaker, anthropic: breaker, gemini: breaker })
    allow(PosthogService).to receive(:enabled?).and_return(true)
  end

  def events(name)
    enqueued_jobs.select { |job| job["job_class"] == "PosthogEventJob" }
                 .map { |job| ActiveJob::Arguments.deserialize(job["arguments"]).first }
                 .select { |args| args[:event] == name }
  end

  def properties(name)
    events(name).map { |event| event[:properties].to_h.stringify_keys }
  end

  def reply_with(url, body, status: 200)
    stub_request(:post, url).to_return(status: status, body: body.to_json)
  end

  it "records a provider call with the served model, tokens and trace" do
    reply_with(openai_url, reply)
    trace = described_class.start_trace(user: user, workspace: workspace, feature: "generate_post")

    Ai::OpenaiService.new.generate_text(prompt: "Hi", system_prompt: "Be brief")

    expect(events("$ai_generation").first[:distinct_id]).to eq(user.id.to_s)
    expect(properties("$ai_generation").first).to include(
      "$ai_provider" => "openai",
      "$ai_model" => "gpt-6-luna-2026-10-01",
      "$ai_input_tokens" => 12,
      "$ai_output_tokens" => 5,
      "$ai_cache_read_input_tokens" => 4,
      "$ai_trace_id" => trace.trace_id,
      "$ai_is_error" => false,
      "$ai_span_name" => "generate_post",
      "workspace_id" => workspace.id.to_s
    )
  end

  it "records a failed call as an error and still raises" do
    reply_with(openai_url, { error: { message: "bad key" } }, status: 401)
    described_class.start_trace(user: user, workspace: workspace, feature: "generate_post")

    expect { Ai::OpenaiService.new.generate_text(prompt: "Hi") }.to raise_error(Ai::BaseService::ProviderError)

    expect(properties("$ai_generation").first).to include("$ai_is_error" => true, "$ai_http_status" => 401)
  end

  it "attributes usage to the provider that answered after a fallback" do
    reply_with(openai_url, { error: { message: "down" } }, status: 500)
    reply_with(%r{api\.anthropic\.com/v1/messages},
               { model: "claude-sonnet-4-6", content: [{ type: "text", text: "Hi" }],
                 usage: { input_tokens: 3, output_tokens: 2 }, stop_reason: "end_turn" })
    allow(Rails.cache).to receive(:read).and_return(nil)
    allow(Rails.cache).to receive(:read).with("ai_config:fallback_provider").and_return("anthropic")
    described_class.start_trace(user: user, workspace: workspace, feature: "generate_post")
    service = Ai::BaseService.new(provider: :openai)

    service.with_fallback { |provider| provider.generate_text(prompt: "Hi") }
    service.log_usage(user: user, workspace: workspace, feature: "generate_post", input_tokens: 3, output_tokens: 2)

    sent = properties("$ai_generation")
    expect(sent.pluck("$ai_provider")).to eq(%w[openai anthropic])
    expect(sent.pluck("$ai_trace_id").uniq.size).to eq(1)
    expect(AiUsageLog.last.model_name).to eq("claude-sonnet-4-6")
  end

  it "leaves prompts and replies out when content capture is off" do
    allow(ENV).to receive(:[]).with("POSTHOG_AI_CAPTURE_CONTENT").and_return("false")
    reply_with(openai_url, reply)

    Ai::OpenaiService.new.generate_text(prompt: "secret plan")

    expect(properties("$ai_generation").first.keys).not_to include("$ai_input", "$ai_output_choices")
  end

  it "traces both attempts of an agent provider fallback" do
    config = RubyPi::Configuration.new
    config.gemini_api_key = "g"
    config.anthropic_api_key = "a"
    config.max_retries = 0
    trace = described_class.build_trace(user: user, workspace: workspace, feature: "avatar_chat", session_id: "conv-1")
    primary, backup = [%i[gemini gemini-3.6-flash], %i[anthropic claude-sonnet-4-6]].map do |provider, model|
      Ai::ObservedRubyPiProvider.wrap(RubyPi::LLM.model(provider, model.to_s, config: config),
                                      trace: trace, span_name: "avatar_chat")
    end
    reply_with(/generativelanguage\.googleapis\.com/, { error: { message: "down" } }, status: 500)
    reply_with(%r{api\.anthropic\.com/v1/messages},
               { content: [{ type: "text", text: "Hi" }], usage: { input_tokens: 7, output_tokens: 3 },
                 stop_reason: "end_turn" })

    RubyPi::LLM::Fallback.new(primary: primary, fallback: backup, config: config)
                         .complete(messages: [{ role: :user, content: "Hi" }])

    failed, answered = properties("$ai_generation")
    expect(failed).to include("$ai_provider" => "gemini", "$ai_is_error" => true)
    expect(answered).to include("$ai_provider" => "anthropic", "$ai_input_tokens" => 7, "$ai_output_tokens" => 3,
                                "$ai_session_id" => "conv-1", "$ai_trace_id" => trace.trace_id)
  end

  it "nests what is recorded under a child trace inside its span, and names the agent run" do
    trace = described_class.build_trace(user: user, workspace: workspace, feature: "agent:writer")
                           .child(span_id: "run-span", agent: "writer", agent_run_id: "run-1")

    described_class.generation(trace: trace, provider: "typesafe", model: "jev-1.16.0", latency: 0.2,
                               input_tokens: 10, output_tokens: 0, input_cost_usd: 0.25, output_cost_usd: 0)
    described_class.span(trace: trace, name: "tool:ping", latency: 0.1)
    described_class.span(trace: trace, name: "agent:writer", latency: 1, span_id: "run-span", parent_id: "outer")

    generation = properties("$ai_generation").first
    expect(generation).to include("$ai_parent_id" => "run-span", "agent" => "writer", "agent_run_id" => "run-1",
                                  "$ai_input_cost_usd" => 0.25, "$ai_total_cost_usd" => 0.25)
    tool, run = properties("$ai_span")
    expect(tool).to include("$ai_parent_id" => "run-span")
    expect(run).to include("$ai_span_id" => "run-span", "$ai_parent_id" => "outer")
  end

  it "leaves generations outside an agent run at the top of their trace, priced by PostHog" do
    trace = described_class.start_trace(user: user, workspace: workspace, feature: "generate_post")

    described_class.generation(trace: trace, provider: "openai", model: "gpt", latency: 0.1)

    expect(properties("$ai_generation").first.keys)
      .not_to include("$ai_parent_id", "$ai_input_cost_usd", "agent", "agent_run_id")
  end
end
