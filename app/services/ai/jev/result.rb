# frozen_string_literal: true

module Ai
  module Jev
    # Every answer from one request, by question id.
    Result = Data.define(:answers, :model, :input_tokens, :cost_usd) do
      def [](id)
        answers.fetch(id.to_s)
      end
    end
  end
end
