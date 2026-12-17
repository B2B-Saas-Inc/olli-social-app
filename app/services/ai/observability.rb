# frozen_string_literal: true

module Ai
  # PostHog AI Observability events: $ai_generation for every model call,
  # $ai_span for tool calls and $ai_trace for multi-step runs. PostHog prices
  # generations from the provider, model and token counts.
  #
  # Set POSTHOG_AI_CAPTURE_CONTENT=false to keep prompts and replies out.
  module Observability
    # Leaves room under PostHog's 1 MB event limit for both input and output.
    MAX_CONTENT_BYTES = 350_000

    module_function

    def start_trace(user:, workspace:, feature:, session_id: nil)
      Current.trace = build_trace(user: user, workspace: workspace, feature: feature, session_id: session_id)
    end

    def build_trace(user:, workspace:, feature:, session_id: nil)
      Trace.new(distinct_id: user.id.to_s, workspace_id: workspace.id.to_s, feature: feature.to_s,
                trace_id: SecureRandom.uuid, session_id: session_id&.to_s)
    end

    def current
      Current.trace
    end

    # Every field is optional detail about one call, passed by name. Costs
    # are for models PostHog cannot price itself (Jev); PostHog uses them as
    # given.
    # rubocop:disable Metrics/ParameterLists
    def generation(provider:, model:, latency:, trace: current, input: nil, output: nil, input_tokens: nil,
                   output_tokens: nil, cache_read_tokens: nil, cache_creation_tokens: nil, stop_reason: nil,
                   max_tokens: nil, temperature: nil, tools: nil, stream: nil, time_to_first_token: nil,
                   span_name: nil, error: nil, http_status: nil, input_cost_usd: nil, output_cost_usd: nil)
      trace&.served = { provider: provider.to_s, model: model.to_s }

      emit("$ai_generation", trace, {
        "$ai_span_id" => SecureRandom.uuid,
        "$ai_span_name" => span_name || trace&.feature,
        "$ai_parent_id" => trace&.parent_span_id,
        "$ai_provider" => provider.to_s,
        "$ai_model" => model.to_s,
        "$ai_input" => content(input),
        "$ai_output_choices" => content(output),
        "$ai_input_tokens" => input_tokens,
        "$ai_output_tokens" => output_tokens,
        "$ai_cache_read_input_tokens" => cache_read_tokens,
        "$ai_cache_creation_input_tokens" => cache_creation_tokens,
        "$ai_latency" => latency&.round(3),
        "$ai_time_to_first_token" => time_to_first_token&.round(3),
        "$ai_stream" => stream,
        "$ai_stop_reason" => stop_reason,
        "$ai_max_tokens" => max_tokens,
        "$ai_temperature" => temperature,
        "$ai_tools" => tools.presence,
        "$ai_prompt_name" => trace&.prompt&.dig(:name),
        "$ai_prompt_version" => trace&.prompt&.dig(:version)
      }.merge(Properties.cost(input_cost_usd, output_cost_usd), Properties.error(error, http_status)))
    end
    # rubocop:enable Metrics/ParameterLists

    # A step inside a trace: a tool call, an eval, or a whole agent run. It
    # nests under +parent_id+, else the trace's current span, else the trace.
    def span(name:, latency:, trace: current, input: nil, output: nil, error: nil, span_id: nil, parent_id: nil)
      emit("$ai_span", trace, {
        "$ai_span_id" => span_id || SecureRandom.uuid,
        "$ai_span_name" => name.to_s,
        "$ai_parent_id" => parent_id || trace&.parent_span_id || trace&.trace_id,
        "$ai_input_state" => content(input),
        "$ai_output_state" => content(output),
        "$ai_latency" => latency&.round(3)
      }.merge(Properties.error(error, nil)))
    end

    def trace_event(latency:, trace: current, input: nil, output: nil, error: nil)
      emit("$ai_trace", trace, {
        "$ai_span_name" => trace&.feature,
        "$ai_input_state" => content(input),
        "$ai_output_state" => content(output),
        "$ai_latency" => latency&.round(3)
      }.merge(Properties.error(error, nil)))
    end

    # A product event tied to a trace, such as an eval result. Not an $ai_
    # event: PostHog keeps that prefix for its own events.
    def capture(event, trace: current, properties: {})
      emit(event, trace, properties.transform_keys(&:to_s))
    end

    # Tracing must never change the outcome of the call being traced.
    def emit(event, trace, properties)
      return unless PosthogService.enabled?

      properties = properties.merge(
        "$ai_trace_id" => trace&.trace_id || SecureRandom.uuid,
        "$ai_session_id" => trace&.session_id,
        "feature" => trace&.feature,
        "workspace_id" => trace&.workspace_id,
        "agent" => trace&.agent,
        "agent_run_id" => trace&.agent_run_id
      )
      properties["$groups"] = { "workspace" => trace.workspace_id } if trace&.workspace_id
      properties["$process_person_profile"] = false unless trace&.distinct_id

      PosthogEventJob.perform_later(
        distinct_id: trace&.distinct_id || "olli-system",
        event: event,
        properties: properties.compact.merge("$ai_session_id" => trace&.session_id),
        timestamp: Time.current.iso8601(3)
      )
    rescue StandardError => e
      Rails.logger.warn("[AI] Failed to record #{event}: #{e.message}")
    end

    # JSON-safe copy of prompt or reply content, or nil when content capture is
    # off. Oversized content is replaced by its truncated JSON.
    def content(value)
      return nil if value.nil? || ENV["POSTHOG_AI_CAPTURE_CONTENT"] == "false"

      json = value.as_json
      encoded = json.to_json
      return json if encoded.bytesize <= MAX_CONTENT_BYTES

      "#{encoded.byteslice(0, MAX_CONTENT_BYTES).scrub("")} [truncated]"
    end
  end
end
