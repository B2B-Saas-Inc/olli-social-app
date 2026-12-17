# frozen_string_literal: true

module Agents
  class ContextSteward
    # Jev's check that a proposed note says only what its evidence says.
    # Without Jev the note still needs evidence, and a person approves it.
    class EvidenceCheck
      SUPPORTED = 0.6

      def initialize(note:, evidence:, client: Ai::Jev::Client.new)
        @note = note
        @evidence = evidence
        @client = client
      end

      def problem
        return "Quote the sentence the note comes from as evidence." if @evidence.strip.length < 10
        return nil unless Ai::Jev.enabled?

        question = Ai::Jev::Question.noul(:supported, "Is everything `note` says stated or directly implied by `evidence`?")
        answer = @client.ask(state: { note: @note, evidence: @evidence }, questions: [question],
                             span_name: "evidence_check")[:supported]
        check = Ai::Evals::Check.jev(:supported, answer, pass_if: ->(a) { a.value >= SUPPORTED })
        Ai::Evals.record(suite: "context_evidence", checks: [check])
        check.passed ? nil : "The evidence does not support the note; propose only what the post says."
      rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
        Rails.logger.warn("[ContextSteward] Evidence not checked: #{e.message}")
        nil
      end
    end
  end
end
