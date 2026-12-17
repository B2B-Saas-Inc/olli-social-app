# frozen_string_literal: true

module Ai
  # TypeSafe's Jev model: typed judgments (yes/no probabilities, choices,
  # scores) about text, used to check and rank what Olli's agents write.
  # See https://docs.typesafe.ai. The API key stays on the server.
  module Jev
    # Pinned to the long-term-support release so answers don't move under us.
    DEFAULT_MODEL = "jev-1.16.0"

    # US dollars per million input tokens. Output tokens are free. Each price
    # holds until the date after it (exclusive); the last has no end.
    PRICES = [
      { until: Date.new(2027, 1, 1), input_usd_per_million: BigDecimal("0.021") },
      { until: nil, input_usd_per_million: BigDecimal("0.042") }
    ].freeze

    # No key is set, or the service is failing: callers skip their Jev checks.
    class Unavailable < StandardError; end

    # Jev refused the request or answered in a shape we don't understand.
    class Error < StandardError; end

    module_function

    def enabled?
      ENV["TYPESAFE_API_KEY"].present?
    end

    def model
      ENV.fetch("JEV_MODEL", DEFAULT_MODEL)
    end

    def input_cost_usd(input_tokens, on: Date.current)
      price = PRICES.find { |row| row[:until].nil? || on < row[:until] }
      (input_tokens.to_i * price[:input_usd_per_million] / 1_000_000).round(8)
    end
  end
end
