# frozen_string_literal: true

module Ai
  # Records the checks an agent ran on its own output, so PostHog shows them
  # inside the run's trace and can chart pass rates.
  #
  #   Ai::Evals.record(suite: "writer_linkedin", subject: "candidate-2", checks: [
  #     Ai::Evals::Check.code(:length, passed: text.length <= 3000, value: text.length),
  #     Ai::Evals::Check.jev(:invented_fact, result[:invented_fact], pass_if: ->(a) { a.value < 0.3 })
  #   ])
  #
  # Each check becomes one agent_eval event, and the suite one $ai_span named
  # eval:<suite> under the trace's current span. Returns the checks; see
  # #passed?.
  module Evals
    EVENT = "agent_eval"

    # One check. +kind+ is "code" or "jev"; +value+ is what was measured
    # (a length, a probability, a choice); +skipped+ when Jev was unavailable.
    Check = Data.define(:name, :kind, :passed, :value, :confidence, :skipped) do
      def self.code(name, passed:, value: nil)
        new(name: name.to_s, kind: "code", passed: passed ? true : false, value: value, confidence: nil,
            skipped: false)
      end

      def self.jev(name, answer, pass_if:)
        new(name: name.to_s, kind: "jev", passed: pass_if.call(answer) ? true : false, value: answer.value,
            confidence: answer.confidence, skipped: false)
      end

      def self.skipped(name, kind: "jev")
        new(name: name.to_s, kind: kind, passed: nil, value: nil, confidence: nil, skipped: true)
      end

      def to_h
        { "check" => name, "kind" => kind, "passed" => passed, "value" => value, "confidence" => confidence,
          "skipped" => skipped }.compact
      end
    end

    module_function

    # True when no check that ran failed.
    def passed?(checks)
      checks.none? { |check| check.passed == false }
    end

    def record(suite:, checks:, subject: nil, trace: Ai::Observability.current, latency: nil)
      checks.each do |check|
        Ai::Observability.capture(EVENT, trace: trace,
                                         properties: check.to_h.merge("suite" => suite.to_s, "subject" => subject))
      end
      Ai::Observability.span(
        trace: trace, name: "eval:#{suite}", latency: latency,
        input: { subject: subject }.compact,
        output: { passed: passed?(checks), checks: checks.map(&:to_h) }
      )
      checks
    end
  end
end
