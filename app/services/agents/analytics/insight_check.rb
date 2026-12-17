# frozen_string_literal: true

module Agents
  class Analytics
    # Checks an insight before it is saved. Code checks that it cites findings
    # the agent was shown and stays short; Jev checks that the numbers in
    # those findings support it and that a writer could act on it. Without
    # Jev only the code checks run.
    class InsightCheck
      SUPPORTED = 0.6
      ACTIONABLE = 0.5
      MAX_CHARS = 600

      def initialize(insight:, findings:, client: Ai::Jev::Client.new)
        @insight = insight.to_s.strip
        @findings = findings
        @client = client
      end

      # nil when the insight may be saved, or what to fix.
      def problem
        code = code_problem
        return code if code
        return nil unless Ai::Jev.enabled?

        jev_problem
      rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
        Rails.logger.warn("[Analytics] Insight not checked by Jev: #{e.message}")
        nil
      end

      private

      def code_problem
        return "Cite the finding ids from performance that show this." if @findings.empty?
        return "Keep an insight under #{MAX_CHARS} characters." if @insight.length > MAX_CHARS

        nil
      end

      def jev_problem
        answers = @client.ask(state: { insight: @insight, findings: @findings }, questions: questions,
                              span_name: "insight_check")
        checks = [
          Ai::Evals::Check.jev(:supported, answers[:supported], pass_if: ->(a) { a.value >= SUPPORTED }),
          Ai::Evals::Check.jev(:actionable, answers[:actionable], pass_if: ->(a) { a.value >= ACTIONABLE })
        ]
        Ai::Evals.record(suite: "analytics_insight", checks: checks)
        return "The findings do not support this; say only what their numbers show." unless checks[0].passed
        return "Say what a writer or scheduler should do or avoid." unless checks[1].passed

        nil
      end

      def questions
        [
          Ai::Jev::Question.noul(:supported,
                                 "Is every number, comparison and claim in `insight` stated by, or directly " \
                                 "computable from, the posts, medians and lifts in `findings`? A claim that one " \
                                 "thing causes another is not supported."),
          Ai::Jev::Question.noul(:actionable,
                                 "Does `insight` tell someone writing or scheduling social posts something specific " \
                                 "to do more of, do less of, or try?")
        ]
      end
    end
  end
end
