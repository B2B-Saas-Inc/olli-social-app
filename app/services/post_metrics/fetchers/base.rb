# frozen_string_literal: true

module PostMetrics
  module Fetchers
    # Reads the numbers of one connection's published posts. Subclasses return
    # { event => { "likes" => 3, ... } } for the posts the network answered for,
    # using the keys in PostMetrics::KEYS. A post the network leaves out is
    # skipped, not zeroed.
    class Base
      # The most posts read per connection in one run.
      MAX_POSTS = 200

      attr_reader :integration

      def initialize(integration)
        @integration = integration
      end

      # Whether this connection can be read at all. When false, #unavailable_reason says why.
      def available?
        true
      end

      def unavailable_reason
        nil
      end

      def fetch(_events)
        raise NotImplementedError
      end

      # After #fetch: why some numbers were left out though the read worked, or nil.
      def warning
        nil
      end

      private

      # The value of each named metric in a Graph API insights list.
      def insight_values(insights)
        Array(insights).to_h do |metric|
          [metric["name"], metric.dig("values", 0, "value") || metric.dig("total_value", "value")]
        end
      end

      def sum(*values)
        values.compact.empty? ? nil : values.sum(&:to_i)
      end
    end
  end
end
