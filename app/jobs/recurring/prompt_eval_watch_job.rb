# frozen_string_literal: true

module Recurring
  # Starts an offline eval when a writer prompt's released version in PostHog
  # has none yet, so releasing a version there is all a person does; the
  # writers get it once it passes (Agents::PromptGate).
  class PromptEvalWatchJob < ApplicationJob
    queue_as :low_priority

    def perform
      return unless PosthogPromptsService.configured? && Ai::Jev.enabled?

      Agents::PromptGate.prompt_names.each { |name| watch(name) }
    end

    private

    def watch(name)
      released = PosthogPromptsService.released(name)
      return unless released

      return if PromptEval.for_prompt(name).exists?(version: released["version"])

      Agents::OfflineEval.start(prompt_name: name, version: released["version"])
    rescue Agents::OfflineEval::Error => e
      Rails.logger.info("[PromptEvalWatchJob] #{name}: #{e.message}")
    end
  end
end
