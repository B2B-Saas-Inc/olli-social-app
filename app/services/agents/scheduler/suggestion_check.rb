# frozen_string_literal: true

module Agents
  class Scheduler
    # Checks a suggested time's reason before it is saved. Code checks it is
    # there and short; Jev checks that what it says about the time (the day,
    # the holiday, how past posts did) is in the candidate it was picked
    # from. Without Jev only the code checks run.
    class SuggestionCheck
      SUPPORTED = 0.6
      MAX_CHARS = 300

      # ask: called with state:, questions:, span_name:, returns Jev's answers.
      def initialize(reason:, candidate:, ask:, trace: nil, subject: nil)
        @reason = reason.to_s.strip
        @candidate = candidate
        @ask = ask
        @trace = trace
        @subject = subject
      end

      # nil when the suggestion may be saved, or what to fix.
      def problem
        return "Say in a sentence why this time suits the post." if @reason.empty?
        return "Keep the reason under #{MAX_CHARS} characters." if @reason.length > MAX_CHARS
        return nil unless Ai::Jev.enabled?

        jev_problem
      rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
        Rails.logger.warn("[Scheduler] Suggestion not checked by Jev: #{e.message}")
        nil
      end

      private

      def jev_problem
        answers = @ask.call(state: { reason: @reason, candidate: @candidate }, questions: [question],
                            span_name: "schedule_suggestion_check")
        check = Ai::Evals::Check.jev(:supported, answers[:supported], pass_if: ->(a) { a.value >= SUPPORTED })
        Ai::Evals.record(suite: "scheduler_suggestion", checks: [check], subject: @subject, trace: @trace)
        check.passed ? nil : "The reason claims more than the candidate shows; say only what its data shows."
      end

      def question
        Ai::Jev::Question.noul(:supported,
                               "Is everything `reason` says about this time (its day, its part of the day, any " \
                               "holiday, and how past posts did then) stated in `candidate`? Lifts in " \
                               "`candidate.findings` are changes against the usual post, so 0.3 is about 30% more. " \
                               "What it says about the post itself needs no support.")
      end
    end
  end
end
