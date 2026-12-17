# frozen_string_literal: true

module Agents
  class PlatformWriter
    # Jev's review of a batch of candidates, in one request.
    #
    # Gates (Noul) drop a candidate: a fact, number or quote that is not in
    # the sources or the notes; bait for comments; internal details; the wrong
    # shape for the network. Scores (Score, 0 to 2) rank the rest: how much it
    # reads like the author, how specific it is, how fresh its first line is,
    # and how well it takes the angle. #rank is their weighted mean, 0 to 1.
    class Judge
      Verdict = Data.define(:gates, :scores, :rank) do
        def passed? = gates.values.none? { |gate| gate[:failed] }
        def failed_gates = gates.select { |_, gate| gate[:failed] }.keys
      end

      GATE_LIMIT = 0.5
      # Kept apart so the analytics agent can re-weight them later.
      WEIGHTS = { voice: 1.0, specific: 1.0, opening: 1.0, angle: 1.0 }.freeze
      LEVELS = 2.0
      REASONS = {
        invented: "states a fact, number, name or quote that is not in the brief, the sources, the notes or the " \
                  "author's own posts",
        bait: "asks for comments, likes or shares to game reach",
        internal: "reveals something the company would keep internal",
        shape: "doesn't have the shape of a good post on this network"
      }.freeze

      def initialize(writer:, spec:, brief:)
        @writer = writer
        @spec = spec
        @brief = brief
      end

      # +candidates+: the texts. +author_posts+: the author's own posts.
      # Returns one Verdict per candidate, in order.
      def call(candidates, author_posts:)
        questions = candidates.each_index.flat_map { |i| gate_questions(i) + score_questions(i, author_posts.any?) }
        state = @brief.merge("candidates" => candidates, "author_posts" => author_posts.first(8))
        result = @writer.ask_jev(state: state, questions: questions, span_name: "writer_judge")
        candidates.each_index.map { |i| verdict(result, i, author_posts.any?) }
      end

      private

      def gate_questions(index)
        c = "`candidates[#{index}]`"
        [
          Ai::Jev::Question.noul("invented_#{index}", "Does #{c} state a fact, number, name, date or quote that is not " \
                                                      "in `goal`, `direction`, `sources`, `notes` or the author's own " \
                                                      "`author_posts`? The author's and the company's names don't count."),
          Ai::Jev::Question.noul("bait_#{index}", "Does #{c} ask readers to comment, like, share, tag someone or type a " \
                                                  "word mainly to game reach, rather than asking something the author " \
                                                  "wants answered?"),
          Ai::Jev::Question.noul("internal_#{index}", "Does #{c} reveal something a company would keep internal, such " \
                                                      "as unannounced plans, revenue, salaries, private customer names " \
                                                      "or security details, that `goal` and `sources` don't make public?"),
          Ai::Jev::Question.noul("shape_#{index}", "Is this true of #{c}: #{@spec.shape}")
        ]
      end

      def score_questions(index, voice)
        c = "`candidates[#{index}]`"
        list = [
          Ai::Jev::Question.score("specific_#{index}", "How specific is #{c}: does it use concrete details from " \
                                                       "`sources`, `notes` and `goal` rather than general statements?",
                                  ["General statements anyone could make", "Some concrete details",
                                   "Concrete details throughout"]),
          Ai::Jev::Question.score("opening_#{index}", "How fresh is the first line of #{c}?",
                                  ["A stock opener seen on countless posts, like 'Excited to announce' or " \
                                   "'In today's fast-paced world'", "Plain but ordinary",
                                   "Particular to this post and its author"]),
          Ai::Jev::Question.score("angle_#{index}", "How well does #{c} take the angle `angle`?",
                                  ["Ignores the angle", "Touches the angle", "Built around the angle"])
        ]
        return list unless voice

        list << Ai::Jev::Question.score("voice_#{index}", "How closely does #{c} read as written by the author of " \
                                                          "`author_posts`, in rhythm, word choice and habits?",
                                        ["Unlike their posts", "Somewhat like their posts", "Could pass as theirs"])
      end

      def verdict(result, index, voice)
        gates = REASONS.keys.to_h do |name|
          answer = result["#{name}_#{index}"]
          failed = name == :shape ? answer.value < GATE_LIMIT : answer.value >= GATE_LIMIT
          [name, { answer: answer, failed: failed }]
        end
        names = voice ? WEIGHTS.keys : WEIGHTS.keys - [:voice]
        scores = names.index_with { |name| result["#{name}_#{index}"] }
        Verdict.new(gates: gates, scores: scores, rank: rank(scores))
      end

      def rank(scores)
        total = scores.sum { |name, answer| WEIGHTS[name] * answer.value / LEVELS }
        (total / scores.keys.sum { |name| WEIGHTS[name] }).round(3)
      end
    end
  end
end
