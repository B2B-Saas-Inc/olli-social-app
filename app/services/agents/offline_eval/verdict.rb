# frozen_string_literal: true

module Agents
  class OfflineEval
    # Sums up an eval's cases and decides whether the new version passes (see
    # OfflineEval for the rule). A side failed a brief when its run failed or
    # kept no post without asking the person for a detail.
    class Verdict
      def initialize(cases)
        @cases = cases.reject { |row| row["skipped"] }
      end

      def summary
        base = side("baseline")
        cand = side("candidate")
        preference = mean(@cases.filter_map { |row| row["preference"] })
        reasons = reasons(base, cand, preference)
        { "cases" => @cases.size, "baseline" => base, "candidate" => cand, "preference" => preference,
          "passed" => reasons.empty?, "reasons" => reasons }
      end

      private

      def side(name)
        arms = @cases.pluck(name)
        { "failed" => arms.count { |arm| failed?(arm) }, "asked" => arms.count { |arm| arm["asked"] },
          "mean_rank" => mean(ranked_pairs.map { |row| row[name]["best_rank"] }) }
      end

      # Only briefs where both sides have a ranked post, so a failure doesn't
      # move the mean.
      def ranked_pairs
        @cases.select { |row| row.dig("baseline", "best_rank") && row.dig("candidate", "best_rank") }
      end

      def failed?(arm)
        arm["status"] != "succeeded" || (arm["kept"].to_i.zero? && !arm["asked"])
      end

      def reasons(base, cand, preference)
        reasons = []
        too_few = "Only #{@cases.size} past briefs could be replayed; at least #{MIN_CASES} are needed."
        reasons << too_few if @cases.size < MIN_CASES
        if cand["failed"] > base["failed"] + MAX_EXTRA_FAILURES
          reasons << "It failed #{cand["failed"]} briefs; the version in use failed #{base["failed"]}."
        end
        if base["mean_rank"] && cand["mean_rank"] && cand["mean_rank"] < base["mean_rank"] - MAX_RANK_DROP
          reasons << "Its posts ranked #{cand["mean_rank"]} on average; the version in use ranked #{base["mean_rank"]}."
        end
        if preference && preference < MIN_PREFERENCE
          reasons << "Authors would prefer its posts #{(preference * 100).round}% of the time; it needs " \
                     "#{(MIN_PREFERENCE * 100).round}%."
        end
        reasons
      end

      def mean(values)
        values.empty? ? nil : (values.sum.to_f / values.size).round(3)
      end
    end
  end
end
