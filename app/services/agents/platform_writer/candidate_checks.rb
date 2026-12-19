# frozen_string_literal: true

module Agents
  class PlatformWriter
    # The checks code can make on a candidate post: its length, the company's
    # blocked words, placeholders, hashtags, links the writer wasn't given,
    # and markdown where the network shows it as symbols. A link counts as
    # given when it appears in a source (its address or its text) or in
    # +given+: the goal, angle, direction and notes. Links are compared without
    # scheme, "www.", query, fragment or trailing slash. Returns one
    # Ai::Evals::Check per rule, and the problems as sentences for the writer.
    class CandidateChecks
      Report = Data.define(:checks, :problems) do
        def passed? = problems.empty?
      end

      PLACEHOLDER = /\[[A-Z][^\]]{0,40}\]|\{\{|\bTODO\b|lorem ipsum|\bX{2,}%?|<insert/i
      HASHTAG = /(?:^|\s)#[[:alnum:]_]+/
      URL = %r{https?://[^\s)]+}
      MARKDOWN = /\*\*|__|^\s*#+\s/

      def initialize(spec:, workspace:, sources:, given: "")
        @spec = spec
        @blocked = Array(workspace.settings.to_h["brand_block_list"]).map(&:to_s).map(&:strip).compact_blank
        texts = sources.flat_map { |source| [source["url"], source["text"]] } << given
        @given_urls = texts.compact.flat_map { |text| text.to_s.scan(URL) }.filter_map { |url| normalize(url) }.uniq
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

        invented = urls - @given_urls
        "Links you weren't given: #{invented.join(", ")}. Use only links from the brief." if invented.any?
      end

      # No network Olli posts to renders markdown: each shows the asterisks.
      def markdown?(text)
        text.match?(MARKDOWN)
      end

      # host/path, lowercased host, for comparing links.
      def normalize(url)
        url = url.to_s.strip.sub(/[.,;:!?'"]+\z/, "")
        uri = URI.parse(url)
        return nil if uri.host.blank?

        "#{uri.host.downcase.delete_prefix("www.")}#{uri.path.to_s.delete_suffix("/")}"
      rescue URI::InvalidURIError
        url.sub(%r{\Ahttps?://(www\.)?}i, "").split(/[?#]/).first.to_s.delete_suffix("/").presence
      end
    end
  end
end
