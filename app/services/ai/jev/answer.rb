# frozen_string_literal: true

module Ai
  module Jev
    # Jev's answer to one question.
    #
    # - noul: +value+ is the probability of yes (0..1); +confidence+ is nil.
    # - choice: +value+ is the chosen option; +probabilities+ by option.
    # - score: +value+ is the probability-weighted level (0 = the first level);
    #   +probabilities+ by level index.
    Answer = Data.define(:id, :type, :value, :confidence, :probabilities) do
      def self.from_api(id, raw)
        type = raw["type"].to_s
        value = case type
                when "noul" then raw["noul"].to_f
                when "choice" then raw["choice"].to_s
                when "score" then raw["score"].to_f
                else raise Error, "Unknown answer type #{type.inspect} for #{id}"
                end
        new(id: id.to_s, type: type, value: value, confidence: raw["confidence"]&.to_f,
            probabilities: raw["probabilities"] || {})
      end

      def yes?(threshold = 0.5)
        type == "noul" && value >= threshold
      end

      def to_h
        { "id" => id, "type" => type, "value" => value, "confidence" => confidence,
          "probabilities" => probabilities }.compact
      end
    end
  end
end
