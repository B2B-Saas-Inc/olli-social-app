# frozen_string_literal: true

class EnrichVisitorJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  def perform(visitor_session_id)
    session = VisitorSession.find(visitor_session_id)
    return if session.enriched?

    enrichment_data = fetch_enrichment(session)

    session.update!(
      email: enrichment_data[:email] || session.email,
      company: enrichment_data[:company] || session.company,
      linkedin_url: enrichment_data[:linkedin_url] || session.linkedin_url,
      enriched_at: Time.current
    )

    Rails.logger.info("[EnrichVisitorJob] Enriched visitor session #{session.id}")
  rescue ActiveRecord::RecordNotFound
    Rails.logger.warn("[EnrichVisitorJob] Visitor session #{visitor_session_id} not found")
  end

  private

  def fetch_enrichment(session)
    # In production, this would call an enrichment API such as:
    # - Clearbit (https://clearbit.com)
    # - Apollo.io (https://www.apollo.io)
    # - Hunter.io (https://hunter.io)
    #
    # Example integration:
    #
    # response = Faraday.get("https://api.clearbit.com/v2/people/find", {
    #   ip: session.page_views.last&.ip_address,
    #   email: session.email
    # }, {
    #   "Authorization" => "Bearer #{ENV['CLEARBIT_API_KEY']}"
    # })
    # data = JSON.parse(response.body)
    # {
    #   email: data.dig("person", "email"),
    #   company: data.dig("company", "name"),
    #   linkedin_url: data.dig("person", "linkedin", "handle")
    # }

    # Stub: return empty hash (no-op enrichment for development)
    Rails.logger.info("[EnrichVisitorJob] Enrichment API not configured - marking as enriched with existing data")
    {
      email: session.email,
      company: session.company,
      linkedin_url: session.linkedin_url
    }
  end
end
