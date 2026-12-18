# frozen_string_literal: true

module Agents
  # One agent: a managed system prompt, its own tools, limits and a PostHog
  # trace. Subclasses set the class attributes and override the hooks below.
  #
  #   class Agents::Example < Agents::Base
  #     self.agent_name = "example"
  #     self.prompt_name = "agent_example"
  #     self.default_prompt = "You ..."
  #
  #     def tools = [delegate_tool(Agents::Other, name: :ask_other, description: "...")]
  #     def parse_output(content) = { "text" => content }
  #   end
  #
  #   Agents::Example.run(workspace:, user:, input: { ... }, trigger: "user")
  #
  # Every run is an AgentRun. A run started from another run's tool shares its
  # trace and nests under it, and what it spends counts against the parent's
  # limit too. A run never raises for a model or tool failure: it returns a
  # failed AgentRun. It raises Agents::Halted when agents are switched off and
  # Agents::BudgetExceeded when the day's allowance is gone, before recording
  # anything.
  class Base
    # The model stopped without an answer, or ran out of steps.
    class Error < StandardError; end

    class_attribute :agent_name, instance_writer: false
    class_attribute :prompt_name, instance_writer: false
    class_attribute :default_prompt, instance_writer: false, default: ""
    class_attribute :max_iterations, instance_writer: false, default: 8
    class_attribute :max_cost_usd, instance_writer: false, default: BigDecimal("0.50")
    class_attribute :tool_timeout, instance_writer: false, default: 60
    # [provider, model]; a nil model is the provider's default in Ai::ModelCatalog.
    class_attribute :primary_model, instance_writer: false, default: [:anthropic, nil]
    class_attribute :fallback_model, instance_writer: false, default: [:gemini, nil]

    attr_reader :workspace, :user, :input, :trigger, :parent, :run_record, :trace

    # A prompt version an offline eval replays with: { "template", "version" }
    # (see Agents::OfflineEval).
    attr_reader :prompt_override

    def self.run(**)
      new(**).run
    end

    # +record+: a queued AgentRun to run, made when the run was asked for
    # (see Api::V1::AgentRunsController). +prompt_override+: see above; only
    # for trigger "eval".
    def initialize(workspace:, input:, trigger:, user: nil, parent: nil, record: nil, prompt_override: nil)
      raise ArgumentError, "A prompt override is only for evals." if prompt_override && trigger.to_s != "eval"

      @prompt_override = prompt_override
      @record = record
      @workspace = workspace
      @user = user
      @input = input.respond_to?(:to_h) ? input.to_h.deep_stringify_keys : { "text" => input.to_s }
      @trigger = parent ? "agent" : trigger.to_s
      @parent = parent
    end

    def run
      @meter = Meter.new(limit_usd: allowance!)
      start_record
      perform
      run_record
    end

    # --- Hooks ---------------------------------------------------------------

    # The RubyPi tools this agent may call.
    def tools
      []
    end

    # The message that starts the run.
    def prompt
      input.to_json
    end

    # The run's output from the model's final reply. Raise to fail the run.
    def parse_output(content)
      { "text" => content.to_s }
    end

    # Variables for {{placeholders}} in the managed prompt.
    def prompt_variables
      {}
    end

    # --- Helpers for subclasses -----------------------------------------------

    # Asks Jev and counts what it cost against this run's limit.
    def ask_jev(state:, questions:, span_name:)
      result = jev_client.ask(state: state, questions: questions, trace: trace, span_name: span_name)
      @meter.charge_usd!(result.cost_usd.to_d)
      result
    end

    def jev_client
      @jev_client ||= Ai::Jev::Client.new
    end

    # A tool that hands work to another agent as a child run and returns its
    # output, or its error.
    def delegate_tool(agent_class, name:, description:, parameters: ::RubyPi::Schema.object)
      ::RubyPi::Tool.define(name: name, description: description, parameters: parameters) do |args|
        child = agent_class.run(workspace: workspace, user: user, input: args, trigger: "agent", parent: self)
        @meter.charge_usd!(child.cost_usd)
        child.status == "succeeded" ? child.output : { "error" => child.error.presence || "The agent failed." }
      rescue Halted, BudgetExceeded => e
        { "error" => e.message }
      end
    end

    private

    # What this run may spend. Raises when agents are off for the workspace or
    # its allowance is gone; a queued run is marked halted first.
    def allowance!
      Control.ensure_allowed!(agent_name, workspace)
      # An eval replays a brief for Olli, not for the workspace's plan.
      UsageEnforcementService.new(workspace).check_ai_request_quota! unless trigger == "eval"
      left = trigger == "eval" ? Budget.global_remaining_usd! : Budget.remaining_usd!(workspace)
      [max_cost_usd.to_d, left].min
    rescue Halted, BudgetExceeded, UsageEnforcementService::QuotaExceededError => e
      @record&.update!(status: "halted", error: e.message, finished_at: Time.current)
      raise
    end

    def perform
      started = monotonic
      previous = Ai::Observability::Current.trace
      Ai::Observability::Current.trace = trace
      result = build_agent.run(prompt)
      raise result.error if result.error
      raise Error, "Stopped after #{max_iterations} steps." if result.respond_to?(:truncated?) && result.truncated?

      finish("succeeded", output: parse_output(result.content))
    rescue BudgetExceeded => e
      finish("halted", error: e.message)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { agent: agent_name, agent_run_id: run_record&.id })
      # Errors of our own are written for the person; others keep their class.
      message = e.is_a?(Error) ? e.message : "#{e.class.name}: #{e.message}"
      finish("failed", error: message.truncate(2000))
    ensure
      trace_run(monotonic - started) if run_record
      Ai::Observability::Current.trace = previous
    end

    def start_record
      span_id = SecureRandom.uuid
      attributes = { status: "running", started_at: Time.current, span_id: span_id,
                     trace_id: parent&.trace&.trace_id || SecureRandom.uuid }
      @run_record = @record&.tap { |record| record.update!(attributes) } || AgentRun.create!(
        workspace: workspace, user: user, parent_run: parent&.run_record, agent: agent_name,
        trigger: trigger, input: input, **attributes
      )
      @trace = Ai::Observability::Trace.new(
        distinct_id: user&.id&.to_s, workspace_id: workspace.id.to_s, feature: "agent:#{agent_name}",
        trace_id: run_record.trace_id, session_id: parent&.trace&.session_id,
        parent_span_id: span_id, agent: agent_name, agent_run_id: run_record.id
      )
    end

    def finish(status, output: {}, error: nil)
      run_record.update!(
        status: status, output: output || {}, error: error, finished_at: Time.current,
        cost_usd: @meter.cost_usd, input_tokens: @meter.input_tokens, output_tokens: @meter.output_tokens
      )
    end

    def build_agent
      ::RubyPi::Agent.new(
        system_prompt: system_prompt,
        model: model,
        tools: tool_registry,
        max_iterations: max_iterations,
        tool_timeout: tool_timeout,
        before_tool_call: ->(call) { tool_started[call_key(call)] = monotonic },
        after_tool_call: ->(call, result) { trace_tool(call, result) }
      )
    end

    def system_prompt
      return overridden_prompt if prompt_override
      return default_prompt if prompt_name.blank?

      PosthogPromptsService.resolve(prompt_name, default: default_prompt, variables: prompt_variables)
    end

    # An eval's version, or the code's default when it has none.
    def overridden_prompt
      trace&.prompt = { name: prompt_name, version: prompt_override["version"] } if prompt_override["version"]
      PosthogPromptsService.compile(prompt_override["template"].presence || default_prompt, prompt_variables)
    end

    def tool_registry
      list = tools
      return nil if list.empty?

      ::RubyPi::Tools::Registry.new.tap { |registry| list.each { |tool| registry.register(in_executor(tool)) } }
    end

    # RubyPi runs each tool in a thread of its own. The Rails executor gives
    # that thread a database connection and hands it back when the tool ends.
    def in_executor(tool)
      ::RubyPi::Tool.define(name: tool.name, description: tool.description, category: tool.category,
                            parameters: tool.parameters) do |args|
        Rails.application.executor.wrap { tool.call(args) }
      end
    end

    def model
      ::RubyPi::LLM::Fallback.new(primary: provider(*primary_model), fallback: provider(*fallback_model),
                                  config: RubyPi.configuration)
    end

    def provider(name, model_name)
      model_name ||= Ai::ModelCatalog.default_model(name)
      llm = ::RubyPi::LLM.model(name, model_name, config: RubyPi.configuration)
      Ai::ObservedRubyPiProvider.wrap(llm, trace: trace, span_name: "agent:#{agent_name}", meter: @meter)
    end

    def tool_started
      @tool_started ||= Concurrent::Map.new
    end

    def call_key(call)
      (call.respond_to?(:id) && call.id) || call.name
    end

    def trace_tool(call, result)
      started = tool_started.delete(call_key(call))
      success = result.respond_to?(:success?) ? result.success? : true
      Ai::Observability.span(
        trace: trace, name: "tool:#{call.name}", latency: started && (monotonic - started),
        input: (call.arguments if call.respond_to?(:arguments)),
        output: result.respond_to?(:to_h) ? result.to_h : result,
        error: (StandardError.new(result.error.to_s) unless success)
      )
    end

    # The run as one span in its trace, under the run that started it; a run
    # nobody started also closes the trace.
    def trace_run(latency)
      error = StandardError.new(run_record.error) if run_record.error.present?
      Ai::Observability.span(
        trace: trace, name: "agent:#{agent_name}", latency: latency, span_id: run_record.span_id,
        parent_id: parent&.run_record&.span_id || run_record.trace_id,
        input: input, output: run_record.output.merge("cost_usd" => run_record.cost_usd.to_f), error: error
      )
      return if parent

      Ai::Observability.trace_event(trace: trace, latency: latency, input: input, output: run_record.output,
                                    error: error)
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
