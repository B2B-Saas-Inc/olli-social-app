# frozen_string_literal: true

module Agents
  # A person's verdict on a draft the agents wrote, recorded as an eval on the
  # writer run's trace in PostHog: whether they approved it, and how much of
  # the agent's text they changed first. These are the outcomes the offline
  # evals learn from. Records numbers only, never the post's text.
  module ReviewSignal
    SUITE = "human_review"
    # Changing at most this share of the words still counts as kept as written.
    KEPT_LIMIT = 0.1

    module_function

    def record(draft, reviewer:, approved:)
      run = draft.agent_run
      return unless run

      change = change_ratio(draft.agent_original_text.to_s, draft.content.to_s)
      Ai::Evals.record(suite: SUITE, subject: draft.id, trace: trace(run, draft, reviewer), checks: [
                         Ai::Evals::Check.code(:approved, passed: approved, value: approved ? "approved" : "rejected"),
                         Ai::Evals::Check.code(:kept_as_written, passed: change <= KEPT_LIMIT, value: change.round(3))
                       ])
    rescue StandardError => e
      Rails.logger.warn("[Agents] Review signal for draft #{draft.id} not recorded: #{e.message}")
      nil
    end

    # The share of words changed between the agent's text and the final one,
    # from 0 (the same) to 1 (nothing in common).
    def change_ratio(before, after)
      old_words = before.split
      new_words = after.split
      return 0.0 if old_words.empty? && new_words.empty?

      1.0 - ((2.0 * common_words(old_words, new_words)) / (old_words.size + new_words.size))
    end

    # The length of the longest run of words the two texts share in order.
    def common_words(old_words, new_words)
      row = Array.new(new_words.size + 1, 0)
      old_words.each do |word|
        previous = 0
        new_words.each_with_index do |other, index|
          current = row[index + 1]
          row[index + 1] = word == other ? previous + 1 : [row[index + 1], row[index]].max
          previous = current
        end
      end
      row.last
    end

    def trace(run, draft, reviewer)
      Ai::Observability::Trace.new(
        distinct_id: reviewer.id.to_s, workspace_id: draft.workspace_id.to_s, feature: "agent:#{run.agent}",
        trace_id: run.trace_id, parent_span_id: run.span_id, agent: run.agent, agent_run_id: run.id
      )
    end
  end
end
