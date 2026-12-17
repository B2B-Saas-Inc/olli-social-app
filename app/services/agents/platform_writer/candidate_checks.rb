# frozen_string_literal: true

module Agents
  class PlatformWriter
    # The checks code can make on a candidate post: its length, the company's
    # blocked words, placeholders, hashtags, links not given in the sources,
    # and markdown where the network shows it as symbols. Returns one
    # Ai::Evals::Check per rule, and the problems as sentences for the writer.
    class CandidateChecks
      Report = Data.define(:checks, :problems) do
        def passed? = problems.empty?
      end

      PLACEHOLDER = /\[[A-Z][^\]]{0,40}\]|\{\{|\bTODO\b|lorem ipsum|\bX{2,}%?|<insert/i
      HASHTAG = /(?:^|\s)#[[:alnum:]_]+/
      URL = %r{https?://[^\s)]+}
      MARKDOWN = /\*\*|__|^\s*#+\s/

      def initialize(spec:, workspace:, sources:)
        @spec = spec
        @blocked = Array(workspace.settings.to_h["brand_block_list"]).map(&:to_s).map(&:strip).compact_blank
        @source_urls = sources.filter_map { |source| normalize(source["url"]) }
      end

      def call(text)
        text = text.to_s
        results = rules(text)
        checks = results.map { |name, problem| Ai::Evals::Check.code(name, passed: problem.nil?) }
        Report.new(checks: checks, problems: results.values.compact)
      end

      private

      def rules(text)
        length = @spec.length_of(text)
        {
          empty: ("The post is empty." if text.strip.empty?),
          length: ("#{length} characters; #{@spec.name} allows #{@spec.limit}." if length > @spec.limit),
          blocked_words: blocked_found(text).presence && "Uses blocked words: #{blocked_found(text).join(", ")}.",
          placeholder: ("Has a placeholder still to fill in." if text.match?(PLACEHOLDER)),
          hashtags: hashtag_problem(text),
          links: link_problem(text),
          markdown: ("#{@spec.name} shows markdown as symbols; write plain text." if markdown?(text))
        }
      end

      def blocked_found(text)
        @blocked.select { |word| text.match?(/(?<![[:alnum:]])#{Regexp.escape(word)}(?![[:alnum:]])/i) }
      end

      def hashtag_problem(text)
        count = text.scan(HASHTAG).size
        "#{count} hashtags; use at most #{@spec.max_hashtags}." if count > @spec.max_hashtags
      end

      def link_problem(text)
        urls = text.scan(URL).map { |url| normalize(url) }
        return nil if urls.empty?
        return "#{@spec.name} posts here carry no links." if @spec.links == :none

        invented = urls - @source_urls
        "Links not in the sources: #{invented.join(", ")}." if invented.any?
      end

      def markdown?(text)
        @spec.platform == "linkedin" && text.match?(MARKDOWN)
      end

      def normalize(url)
        url.to_s.strip.sub(/[.,;:!?]+\z/, "").delete_suffix("/").presence
      end
    end
  end
end
