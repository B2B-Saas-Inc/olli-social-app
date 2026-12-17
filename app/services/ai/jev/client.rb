# frozen_string_literal: true

module Ai
  module Jev
    # Asks Jev questions about one piece of state in a single request and
    # records the call in PostHog as an $ai_generation with its cost.
    #
    #   result = Ai::Jev::Client.new.ask(
    #     state: { post: text, sources: sources },
    #     questions: [Ai::Jev::Question.noul(:invented_fact, "Does `post` state a fact missing from `sources`?")]
    #   )
    #   result[:invented_fact].yes?
    #
    # Raises Unavailable when no key is set or the service is down, and Error
    # when Jev refuses the request.
    class Client
      API_BASE = "https://api.typesafe.ai"

      def initialize(api_key: ENV.fetch("TYPESAFE_API_KEY", nil), model: Jev.model)
        @api_key = api_key
        @model = model
      end

      def ask(state:, questions:, trace: Ai::Observability.current, span_name: "jev")
        raise Unavailable, "TYPESAFE_API_KEY is not set" if @api_key.blank?
        raise ArgumentError, "Ask at least one question" if questions.empty?

        body = { model: @model, state: state, questions: questions.to_h { |q| [q.id, q.to_api] } }
        started = monotonic
        raw = request(body)
        result = parse(raw)
        record(body, result, monotonic - started, trace: trace, span_name: span_name)
        result
      rescue Unavailable, Error => e
        record_failure(body, e, started, trace: trace, span_name: span_name)
        raise
      end

      private

      # Busy or failing answers count towards the circuit breaker; a refused
      # request does not.
      def request(body)
        response = breaker do
          answer = connection.post("/v1/systemone", body.to_json)
          raise Unavailable, failure_message(answer) if answer.status == 429 || answer.status >= 500

          answer
        end
        raise Error, failure_message(response) unless response.success?

        JSON.parse(response.body)
      rescue Faraday::Error, CircuitBreaker::CircuitOpenError => e
        raise Unavailable, e.message
      rescue JSON::ParserError => e
        raise Error, "Jev answered with invalid JSON: #{e.message}"
      end

      def failure_message(response)
        "Jev answered #{response.status}: #{response.body.to_s.truncate(500)}"
      end

      def parse(raw)
        answers = raw.fetch("answers").to_h { |id, answer| [id.to_s, Answer.from_api(id, answer)] }
        input_tokens = raw.dig("usage", "input_tokens").to_i
        Result.new(answers: answers, model: raw["model"].presence || @model, input_tokens: input_tokens,
                   cost_usd: Jev.input_cost_usd(input_tokens))
      rescue KeyError, NoMethodError, TypeError => e
        raise Error, "Jev answered in an unexpected shape: #{e.message}"
      end

      def record(body, result, latency, trace:, span_name:)
        Ai::Observability.generation(
          trace: trace, span_name: span_name, provider: "typesafe", model: result.model, latency: latency,
          input: [{ role: "user", content: body.slice(:state, :questions) }],
          output: [{ role: "assistant", content: result.answers.transform_values(&:to_h) }],
          input_tokens: result.input_tokens, output_tokens: 0, http_status: 200,
          input_cost_usd: result.cost_usd, output_cost_usd: 0
        )
      end

      def record_failure(body, error, started, trace:, span_name:)
        return unless body && started

        Ai::Observability.generation(
          trace: trace, span_name: span_name, provider: "typesafe", model: @model,
          latency: monotonic - started, input: [{ role: "user", content: body.slice(:state, :questions) }],
          error: error
        )
      end

      def breaker(&)
        breaker = Rails.application.config.circuit_breakers&.dig(:typesafe)
        breaker ? breaker.call(&) : yield
      end

      def connection
        @connection ||= Faraday.new(url: API_BASE) do |f|
          f.headers["Authorization"] = "Bearer #{@api_key}"
          f.headers["Content-Type"] = "application/json"
          f.options.timeout = 20
          f.options.open_timeout = 5
          f.adapter Faraday.default_adapter
        end
      end

      def monotonic
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
