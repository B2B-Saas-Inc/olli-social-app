# frozen_string_literal: true

# Reads a Studio template's screenshot with a vision model. A failure leaves
# the template "failed" with a reason the page can show; it is never retried
# on its own, because every try is an AI request the workspace pays for.
class StudioExtractTemplateJob < ApplicationJob
  queue_as :default

  UNAVAILABLE = "Olli could not read this image just now. Try again in a minute."

  def perform(template_id, user_id)
    template = StudioTemplate.find_by(id: template_id)
    user = User.find_by(id: user_id)
    return unless template&.extracting? && user

    result = Ai::StudioTemplateService.new.extract(template: template, user: user)
    template.update!(status: "ready", definition: result[:definition], source_box: result[:source_box],
                     ai_model: result[:model], failure_reason: nil)
  rescue Studio::TemplateSchema::Invalid => e
    fail_template(template, "Olli could not turn this image into a template: #{e.message}")
  rescue Ai::ImageInput::Unreadable
    fail_template(template, "Olli could not open this image. Upload a PNG, JPEG or WebP file.")
  rescue Ai::BaseService::QuotaExceededError => e
    fail_template(template, e.message)
  rescue Ai::BaseService::ProviderError, Ai::BaseService::RateLimitError, Faraday::Error => e
    Rails.error.report(e, handled: true, context: { studio_template_id: template_id })
    fail_template(template, UNAVAILABLE)
  end

  private

  def fail_template(template, reason)
    template&.update!(status: "failed", failure_reason: reason.to_s.slice(0, 250))
  end
end
