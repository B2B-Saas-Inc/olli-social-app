# frozen_string_literal: true

module ContextStore
  # What an agent needs to know for one piece of writing: every live rule and
  # voice for the workspace and the author, then the facts, products,
  # audiences and insights that matter for the brief, best first, within a
  # size budget.
  #
  # Jev scores how useful each of those is for the brief. Without Jev they are
  # ranked by the words they share with the brief, then by age.
  #
  #   pack = ContextStore::Pack.new(workspace:, author:, brief: "Our Q3 launch").call
  #   pack.text    # for a prompt
  #   pack.entries # the entries used, in order
  class Pack
    Result = Data.define(:entries, :text, :ranked_by)

    ALWAYS = %w[rule voice].freeze
    RANKED = %w[fact product audience insight].freeze
    CANDIDATES = 40
    MIN_SCORE = 1.0 # "Somewhat useful" on the three-level scale below
    HEADINGS = {
      "rule" => "Rules (always follow these)",
      "voice" => "Voice",
      "fact" => "Facts you may use",
      "product" => "Products",
      "audience" => "Audience",
      "insight" => "What has worked recently"
    }.freeze

    def initialize(workspace:, brief:, author: nil, platform: nil, max_chars: 6000, client: Ai::Jev::Client.new)
      @workspace = workspace
      @author = author
      @brief = brief.to_s
      @platform = platform
      @max_chars = max_chars
      @client = client
    end

    def call
      live = @workspace.context_entries.live.for_author(@author)
      always = live.where(kind: ALWAYS).order(:kind, :created_at).to_a
      candidates = live.where(kind: RANKED).order(created_at: :desc).limit(CANDIDATES).to_a
      ranked, method = rank(candidates)
      chosen = fit(always + ranked)
      trace(chosen, method, candidates.size)
      Result.new(entries: chosen, text: render(chosen), ranked_by: method)
    end

    private

    def rank(candidates)
      return [[], "none"] if candidates.empty?

      [by_jev(candidates), "jev"]
    rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
      Rails.logger.info("[ContextStore] Ranking context without Jev: #{e.message}")
      [by_words(candidates), "words"]
    end

    def by_jev(candidates)
      raise Ai::Jev::Unavailable, "no key" unless Ai::Jev.enabled?

      state = { brief: @brief, platform: @platform, entries: candidates.map { |entry| describe(entry) } }.compact
      questions = candidates.each_index.map do |i|
        Ai::Jev::Question.score("useful_#{i}",
                                "How useful is `entries[#{i}]` to someone writing a social post about `brief`?",
                                ["Not useful for this post", "Somewhat useful background",
                                 "Directly useful: the post should draw on it"])
      end
      result = @client.ask(state: state, questions: questions, span_name: "context_pack")
      scores = candidates.each_index.to_h { |i| [candidates[i], result["useful_#{i}"].value] }
      scores.select { |_, score| score >= MIN_SCORE }.sort_by { |_, score| -score }.map(&:first)
    end

    def by_words(candidates)
      words = tokens(@brief)
      return candidates.first(12) if words.empty?

      candidates.map { |entry| [entry, (tokens(describe(entry)) & words).size] }
                .select { |_, shared| shared.positive? }
                .sort_by { |entry, shared| [-shared, -entry.created_at.to_i] }
                .first(12).map(&:first)
    end

    def tokens(text)
      text.downcase.scan(/[[:alnum:]]{4,}/).uniq
    end

    def fit(entries)
      used = 0
      entries.take_while do |entry|
        used += describe(entry).length
        used <= @max_chars || ALWAYS.include?(entry.kind)
      end
    end

    def describe(entry)
      entry.title.present? ? "#{entry.title}: #{entry.body}" : entry.body
    end

    def render(entries)
      entries.group_by(&:kind).sort_by { |kind, _| HEADINGS.keys.index(kind) }.map do |kind, group|
        "## #{HEADINGS.fetch(kind)}\n" + group.map { |entry| "- #{describe(entry)}" }.join("\n")
      end.join("\n\n")
    end

    def trace(chosen, method, candidates)
      Ai::Observability.span(name: "context_pack", latency: nil,
                             input: { brief: @brief.truncate(500), author_id: @author&.id, candidates: candidates },
                             output: { ranked_by: method, entry_ids: chosen.map(&:id) })
    end
  end
end
