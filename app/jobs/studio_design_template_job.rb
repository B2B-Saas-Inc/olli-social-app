# frozen_string_literal: true

# Designs a Studio template from the description it was started with. As with
# a screenshot, a failure leaves the template "failed" with a reason and is
# never retried on its own: every try is an AI request the workspace pays for.
class StudioDesignTemplateJob < ApplicationJob
  queue_as :default

  UNAVAILABLE = "Olli could not design this just now. Try again in a minute."

  def perform(template_id, user_id)
    template = StudioTemplate.find_by(id: template_id)
    user = User.find_by(id: user_id)
    return unless template&.extracting? && template.origin == "prompt" && user

    result = Ai::StudioDesignService.new.design(workspace: template.workspace, user: user, prompt: template.prompt,
                                                size: template.source_ref["size"])
    Studio::TemplateBuild.finish!(template, definition: result[:definition], ai_model: result[:model])
  rescue Studio::TemplateSchema::Invalid => e
    Studio::TemplateBuild.fail!(template, "Olli could not turn that description into a design: #{e.message}")
  rescue Ai::BaseService::QuotaExceededError => e
    Studio::TemplateBuild.fail!(template, e.message)
  rescue Ai::BaseService::ProviderError, Ai::BaseService::RateLimitError, Faraday::Error => e
    Rails.error.report(e, handled: true, context: { studio_template_id: template_id })
    Studio::TemplateBuild.fail!(template, UNAVAILABLE)
  end
end
