# frozen_string_literal: true

module Agents
  class ContextSteward
    # Jev's review of a voice card against the posts it was drawn from. A card
    # that claims a habit no post shows, praises the author, or is too vague to
    # write from is sent back. Without Jev the card is not checked.
    class VoiceCardCheck
      UNSUPPORTED = 0.5
      FLATTERING = 0.5
      MIN_USEFUL = 1.0

      def initialize(card:, posts:, client: Ai::Jev::Client.new)
        @card = card
        @posts = posts.pluck("text")
        @client = client
      end

      # Why the card should be rewritten, or nil.
      def problem
        return skipped unless Ai::Jev.enabled?

        result = @client.ask(state: { card: @card, posts: @posts }, questions: QUESTIONS, span_name: "voice_card_check")
        checks = [
          Ai::Evals::Check.jev(:unsupported, result[:unsupported], pass_if: ->(a) { a.value < UNSUPPORTED }),
          Ai::Evals::Check.jev(:flattering, result[:flattering], pass_if: ->(a) { a.value < FLATTERING }),
          Ai::Evals::Check.jev(:useful, result[:useful], pass_if: ->(a) { a.value >= MIN_USEFUL })
        ]
        Ai::Evals.record(suite: "voice_card", checks: checks)
        message(checks.reject(&:passed).map(&:name))
      rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
        Rails.logger.warn("[ContextSteward] Voice card not checked: #{e.message}")
        skipped
      end

      QUESTIONS = [
        Ai::Jev::Question.noul(:unsupported, "Does `card` describe a writing habit, phrase or trait that none of " \
                                             "the texts in `posts` shows?"),
        Ai::Jev::Question.noul(:flattering, "Does `card` praise the writer (calling the writing strong, engaging, " \
                                            "compelling, authentic or similar) instead of only describing it?"),
        Ai::Jev::Question.score(:useful, "How well would `card` let another writer imitate the way `posts` are written?",
                                ["Too vague to imitate", "Gives some usable habits",
                                 "Specific enough to imitate closely"])
      ].freeze

      private

      def message(failed)
        return nil if failed.empty?

        reasons = {
          "unsupported" => "it describes habits the posts don't show",
          "flattering" => "it praises the writer instead of describing how they write",
          "useful" => "it is too vague to write from"
        }
        "Rewrite the card: #{failed.map { |name| reasons[name] }.to_sentence}."
      end

      def skipped
        Ai::Evals.record(suite: "voice_card", checks: %i[unsupported flattering useful].map { |name| Ai::Evals::Check.skipped(name) })
        nil
      end
    end
  end
end
