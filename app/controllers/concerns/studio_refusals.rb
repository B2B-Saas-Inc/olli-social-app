# frozen_string_literal: true

# How the Studio endpoints answer the failures they share: the plan's AI
# allowance used up, the AI provider down, a template that is not valid, and a
# template that could not be started.
module StudioRefusals
  extend ActiveSupport::Concern

  included do
    rescue_from ::Ai::BaseService::QuotaExceededError do |error|
      render json: { error: { code: "AI_QUOTA_EXCEEDED", message: error.message }, upgrade_url: "/billing" },
             status: :too_many_requests
    end
    rescue_from ::Ai::BaseService::RateLimitError, ::Ai::BaseService::ProviderError, Faraday::Error do |error|
      Rails.error.report(error, handled: true)
      render_error("Olli could not write copy just now. Try again in a minute.", status: :service_unavailable,
                                                                                 code: "AI_UNAVAILABLE")
    end
    rescue_from ::Studio::TemplateSchema::Invalid do |error|
      render_error(error.message, code: "INVALID_TEMPLATE")
    end
    rescue_from ::Studio::TemplateStart::Refused do |error|
      render_error(error.message, code: error.code)
    end
  end
end
