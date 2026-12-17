# frozen_string_literal: true

module ContextStore
  # Asks Jev whether a new entry repeats or contradicts a current one of the
  # same kind. Without Jev, nothing is flagged: the fingerprint still stops
  # word-for-word repeats.
  class Hygiene
    Check = Data.define(:duplicate, :contradicts)

    # Same-kind entries compared at most; the newest win.
    LIMIT = 20
    DUPLICATE = 0.8
    CONTRADICTION = 0.7

    def initialize(workspace:, client: Ai::Jev::Client.new)
      @workspace = workspace
      @client = client
    end

    def check(kind:, body:, author: nil)
      existing = @workspace.context_entries.current.where(kind: kind).for_author(author)
                           .order(created_at: :desc).limit(LIMIT).to_a
      return Check.new(duplicate: nil, contradicts: nil) if existing.empty? || !Ai::Jev.enabled?

      result = @client.ask(state: state(body, existing), questions: questions(existing), span_name: "context_hygiene")
      record(result, existing)
      Check.new(duplicate: pick(result, existing, "same", DUPLICATE),
                contradicts: pick(result, existing, "contradicts", CONTRADICTION))
    rescue Ai::Jev::Unavailable, Ai::Jev::Error => e
      Rails.logger.warn("[ContextStore] Skipped duplicate check: #{e.message}")
      Check.new(duplicate: nil, contradicts: nil)
    end

    private

    def state(body, existing)
      { new_entry: body, existing: existing.map { |entry| entry.title.present? ? "#{entry.title}: #{entry.body}" : entry.body } }
    end

    def questions(existing)
      existing.each_index.flat_map do |i|
        [
          Ai::Jev::Question.noul("same_#{i}", "Do `new_entry` and `existing[#{i}]` say the same thing, so that " \
                                              "keeping both adds nothing?"),
          Ai::Jev::Question.noul("contradicts_#{i}", "Would following `new_entry` mean going against " \
                                                     "`existing[#{i}]`, so both cannot be true or followed?")
        ]
      end
    end

    def pick(result, existing, prefix, threshold)
      index = existing.each_index.max_by { |i| result["#{prefix}_#{i}"].value }
      existing[index] if result["#{prefix}_#{index}"].value >= threshold
    end

    def record(result, existing)
      checks = existing.each_index.flat_map do |i|
        [Ai::Evals::Check.jev("same_#{i}", result["same_#{i}"], pass_if: ->(a) { a.value < DUPLICATE }),
         Ai::Evals::Check.jev("contradicts_#{i}", result["contradicts_#{i}"], pass_if: ->(a) { a.value < CONTRADICTION })]
      end
      Ai::Evals.record(suite: "context_hygiene", checks: checks)
    end
  end
end
