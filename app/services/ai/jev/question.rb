# frozen_string_literal: true

module Ai
  module Jev
    # One question for Jev about the state it is given. +id+ is for our code
    # only and is never sent as meaning, so +instructions+ must say everything.
    #
    #   Question.noul(:invented_fact, "Does the post state a fact that is not in `sources`?")
    #   Question.choice(:opening, "How does the post open?", { "story" => "...", "claim" => "..." })
    #   Question.score(:specific, "How specific is the post?", ["Vague", "Some detail", "Concrete"])
    Question = Data.define(:id, :type, :instructions, :criteria) do
      def self.noul(id, instructions)
        new(id: id.to_s, type: "noul", instructions: instructions, criteria: nil)
      end

      # +criteria+: option name => what it means.
      def self.choice(id, instructions, criteria)
        raise ArgumentError, "A choice needs at least two options" if criteria.to_h.size < 2

        new(id: id.to_s, type: "choice", instructions: instructions, criteria: criteria.to_h.transform_keys(&:to_s))
      end

      # +criteria+: the levels in order, lowest first.
      def self.score(id, instructions, criteria)
        raise ArgumentError, "A score needs at least two levels" if Array(criteria).size < 2

        new(id: id.to_s, type: "score", instructions: instructions, criteria: Array(criteria))
      end

      def to_api
        { type: type, instructions: instructions, criteria: criteria }.compact
      end
    end
  end
end
