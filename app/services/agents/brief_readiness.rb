# frozen_string_literal: true

module Agents
  # Whether a brief gives the writers something only the person knows, checked
  # before the avatar hands it on. A topic alone ("AI in marketing") makes a
  # generic post, so the avatar asks the person for one concrete detail first.
  #
  # A brief with sources is ready: they carry the material. Without Jev, or when
  # Jev fails, every brief is ready, and the writers ask for what they lack.
  class BriefReadiness
    READY = 0.5
    QUESTION = "Ask for one concrete detail the post can be built on: something that happened, " \
               "a number, an example, or the person's own view."

    def initialize(brief, client: Ai::Jev::Client.new)
      @brief = brief
      @client = client
    end

    # What to ask the person, or nil when the brief is ready.
    def question
      return nil if @brief.sources.any? || !Ai::Jev.enabled?

      answer = @client.ask(state: { brief: { goal: @brief.goal, angle: @brief.angle }.compact },
                           questions: [anchor_question], span_name: "brief_readiness")[:anchor]
      check = Ai::Evals::Check.jev(:anchor, answer, pass_if: ->(a) { a.value >= READY })
      Ai::Evals.record(suite: "avatar_brief", checks: [check])
      check.passed ? nil : QUESTION
    rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
      Rails.logger.warn("[BriefReadiness] Brief not checked: #{e.message}")
      nil
    end

    private

    def anchor_question
      Ai::Jev::Question.noul(
        :anchor,
        "Does `brief.goal` give at least one concrete detail a social post could be built on: a specific event, " \
        "story, number, example, customer, or the author's own stated opinion? A topic or theme alone, such as " \
        "'AI in marketing' or 'our new feature', does not count."
      )
    end
  end
end
