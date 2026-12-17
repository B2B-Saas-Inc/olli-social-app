# frozen_string_literal: true

module Ai
  module Observability
    # Cost and error properties for AI events.
    module Properties
      module_function

      def cost(input_cost_usd, output_cost_usd)
        return {} if input_cost_usd.nil? && output_cost_usd.nil?

        {
          "$ai_input_cost_usd" => input_cost_usd.to_f,
          "$ai_output_cost_usd" => output_cost_usd.to_f,
          "$ai_total_cost_usd" => input_cost_usd.to_f + output_cost_usd.to_f
        }
      end

      def error(error, http_status)
        return { "$ai_is_error" => false, "$ai_http_status" => http_status }.compact unless error

        {
          "$ai_is_error" => true,
          "$ai_error" => "#{error.class.name}: #{error.message}".truncate(2000),
          "$ai_http_status" => http_status || error.message[/\((\d{3})\)/, 1]&.to_i
        }.compact
      end
    end
  end
end
