# frozen_string_literal: true

module Agents
  class Planner
    # Checks a planned post before it joins the plan. Jev checks that it has
    # a concrete subject a writer can work from, and that it doesn't repeat
    # what the author has posted, has waiting, or already has in this plan.
    # Without Jev it passes.
    class IdeaCheck
      SPECIFIC = 0.5
      REPEATS = 0.6

      # ask: called with state:, questions:, span_name:, returns Jev's answers.
      def initialize(goal:, covered:, ask:, trace: nil, subject: nil)
        @goal = goal
        @covered = covered
        @ask = ask
        @trace = trace
        @subject = subject
      end

      # nil when the post may join the plan, or what to change.
      def problem
        return nil unless Ai::Jev.enabled?

        answers = @ask.call(state: { idea: @goal, earlier_posts: @covered.first(30) }, questions: questions,
                            span_name: "planner_idea_check")
        checks = [
          Ai::Evals::Check.jev(:specific, answers[:specific], pass_if: ->(a) { a.value >= SPECIFIC }),
          Ai::Evals::Check.jev(:new_subject, answers[:repeats], pass_if: ->(a) { a.value < REPEATS })
        ]
        Ai::Evals.record(suite: "planner_idea", checks: checks, subject: @subject, trace: @trace)
        message(checks)
      rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
        Rails.logger.warn("[Planner] Idea not checked by Jev: #{e.message}")
        nil
      end

      private

      def message(checks)
        failed = checks.reject(&:passed).map(&:name).map(&:to_s)
        return nil if failed.empty?
        return "That covers a subject in `earlier_posts`; plan something else." if failed.include?("new_subject")

        "That's a theme, not a subject. Name the event, result, lesson, change or view the post is about."
      end

      def questions
        [
          Ai::Jev::Question.noul(:specific,
                                 "Does `idea` name one concrete subject a post could be about (an event, a result, " \
                                 "a lesson, a product change, a customer story or a clear opinion), rather than a " \
                                 "broad theme such as 'thought leadership', 'industry trends' or 'our values'?"),
          Ai::Jev::Question.noul(:repeats,
                                 "Is `idea` about the same subject as any post in `earlier_posts`, so a reader who " \
                                 "saw that post would find this one a repeat?")
        ]
      end
    end
  end
end
