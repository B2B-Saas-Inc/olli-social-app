# frozen_string_literal: true

module Agents
  class PlatformWriter
    # Checks one submission of candidates: code checks first, then Jev on the
    # ones that pass them. Records every check on the run's trace (suite
    # writer_<platform>, one subject per candidate) and returns, per
    # candidate: index, text, passed, problems, rank, scores and ranked_by.
    # Without Jev the gates are recorded as skipped and candidates keep their
    # order.
    class Review
      def initialize(writer:, spec:, brief:, own_posts:)
        @writer = writer
        @spec = spec
        @brief = brief
        @own_posts = own_posts
        @checks = CandidateChecks.new(spec: spec, workspace: writer.workspace,
                                      sources: Array(writer.input["sources"]),
                                      given: writer.input.values_at("goal", "angle", "direction", "notes").join("\n"))
      end

      def call(candidates)
        reports = candidates.map { |text| @checks.call(text) }
        verdicts = judge(candidates, reports)
        candidates.each_with_index.map do |text, i|
          record(i, reports[i], verdicts&.dig(i))
          review(i, text, reports[i], verdicts&.dig(i))
        end
      end

      private

      # Jev's verdicts by candidate index, for those that passed the code
      # checks; nil without Jev.
      def judge(candidates, reports)
        indexes = reports.each_index.select { |i| reports[i].passed? }
        return {} if indexes.empty?
        return nil unless Ai::Jev.enabled?

        verdicts = Judge.new(writer: @writer, spec: @spec, brief: @brief)
                        .call(indexes.map { |i| candidates[i] }, author_posts: @own_posts)
        indexes.zip(verdicts).to_h
      rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
        Rails.logger.warn("[PlatformWriter] Candidates not judged: #{e.message}")
        nil
      end

      def review(index, text, report, verdict)
        problems = report.problems + Array(verdict&.failed_gates).map { |gate| "It #{Judge::REASONS[gate]}." }
        {
          "index" => index, "text" => text, "passed" => problems.empty?, "problems" => problems,
          "rank" => verdict&.rank, "ranked_by" => verdict ? "jev" : "order",
          "scores" => verdict&.scores&.transform_values { |answer| answer.value.round(2) }&.stringify_keys
        }.compact
      end

      def record(index, report, verdict)
        jev = if verdict
                verdict.gates.map do |name, gate|
                  Ai::Evals::Check.new(name: name.to_s, kind: "jev", passed: !gate[:failed], value: gate[:answer].value,
                                       confidence: nil, skipped: false)
                end
              elsif report.passed?
                Judge::REASONS.keys.map { |name| Ai::Evals::Check.skipped(name) }
              end
        Ai::Evals.record(suite: "writer_#{@spec.platform}", subject: "candidate-#{index}",
                         checks: report.checks + Array(jev), trace: @writer.trace)
      end
    end
  end
end
