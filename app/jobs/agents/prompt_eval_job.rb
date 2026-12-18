# frozen_string_literal: true

module Agents
  # Runs one offline eval (see Agents::OfflineEval).
  class PromptEvalJob < ApplicationJob
    queue_as :low_priority

    def perform(prompt_eval_id)
      record = PromptEval.find_by(id: prompt_eval_id)
      return unless record&.status == "running"

      OfflineEval.new(record).call
    end
  end
end
