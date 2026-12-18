# frozen_string_literal: true

module Agents
  class OfflineEval
    # How strongly the author would sooner publish the new version's best
    # post than the baseline's, 0 to 1. Jev is asked both ways round in one
    # request and the answers averaged, so the order shown doesn't decide it.
    # When only one side wrote a passing post, that side wins outright; when
    # neither did, there is nothing to compare (nil).
    class Comparison
      POST_CHARS = 1500

      def initialize(eval, run)
        @eval = eval
        @run = run
      end

      def call(baseline, candidate)
        base = best(baseline)
        cand = best(candidate)
        return nil if base.nil? && cand.nil?
        return 1.0 if base.nil?
        return 0.0 if cand.nil?

        result = @eval.ask_jev(state: state(cand, base), questions: questions)
        ((result["a_first"].value + (1 - result["b_first"].value)) / 2.0).round(3)
      rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
        Rails.logger.warn("[OfflineEval] Not compared: #{e.message}")
        nil
      end

      private

      def best(run)
        Array(run.output.to_h["candidates"]).first&.dig("text")
      end

      def state(a_post, b_post)
        author = User.find_by(id: @run.input["author_id"])
        posts = author ? ContextSteward.posts_for(@run.workspace, author, limit: 8).pluck("text") : []
        { "goal" => @run.input["goal"].to_s, "angle" => @run.input["angle"].to_s,
          "sources" => Array(@run.input["sources"]).map { |source| source["text"].to_s.truncate(POST_CHARS) },
          "notes" => @run.input["notes"].to_s.truncate(3000), "author_posts" => posts,
          "a" => a_post.truncate(POST_CHARS), "b" => b_post.truncate(POST_CHARS) }
      end

      def questions
        ask = lambda do |first, second|
          "The author of `author_posts` wants a post for `goal` (angle: `angle`). Would they sooner publish " \
            "`#{first}` than `#{second}`? Prefer the one that sounds like their own posts, says something specific " \
            "from `sources` or `notes`, and states nothing that isn't there."
        end
        [Ai::Jev::Question.noul("a_first", ask.call("a", "b")), Ai::Jev::Question.noul("b_first", ask.call("b", "a"))]
      end
    end
  end
end
