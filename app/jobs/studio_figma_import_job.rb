# frozen_string_literal: true

# Brings a Figma frame into the Studio template started for it. A failure
# leaves the template "failed" with a reason the page can show. It is not
# retried on its own: Figma allows some seats only a few file reads a month.
class StudioFigmaImportJob < ApplicationJob
  queue_as :default

  UNAVAILABLE = "Figma could not be reached just now. Try again in a minute."

  def perform(template_id, user_id)
    template = StudioTemplate.find_by(id: template_id)
    user = User.find_by(id: user_id)
    return unless template&.extracting? && template.origin == "figma" && user

    Figma::TemplateImport.new(template: template, user: user).call
  rescue Figma::Error, Studio::TemplateSchema::Invalid => e
    Studio::TemplateBuild.fail!(template, e.message)
  rescue Faraday::Error, ActiveRecord::RecordInvalid => e
    Rails.error.report(e, handled: true, context: { studio_template_id: template_id })
    Studio::TemplateBuild.fail!(template, UNAVAILABLE)
  end
end
