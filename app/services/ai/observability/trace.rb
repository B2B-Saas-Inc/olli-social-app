# frozen_string_literal: true

module Ai
  module Observability
    # One user interaction. +served+ is the provider and model that last
    # answered, which differs from the configured one after a fallback.
    # +parent_span_id+ nests the events recorded under it inside that span
    # (an agent run), and +agent+ and +agent_run_id+ name the run.
    Trace = Struct.new(:distinct_id, :workspace_id, :feature, :trace_id, :session_id, :prompt, :served,
                       :parent_span_id, :agent, :agent_run_id, keyword_init: true) do
      # The same trace, with what is recorded under it nested in +span_id+.
      def child(span_id:, **)
        self.class.new(**to_h, prompt: nil, served: nil, parent_span_id: span_id, **)
      end
    end
  end
end
