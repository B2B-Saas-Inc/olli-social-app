class ProspectEnrichmentJob < ApplicationJob
  queue_as :enrichment

  # Enriches visitor session data with third-party data providers.
  # Phase 2: Implement with Clearbit, Hunter.io, or similar.
  # @param visitor_session_id [String] UUID of the VisitorSession record
  def perform(visitor_session_id)
    session = VisitorSession.find(visitor_session_id)

    return if session.enriched?

    Rails.logger.info("[ProspectEnrichmentJob] Enriching visitor #{session.visitor_id}")

    # Phase 2: Call enrichment API
    # enrichment_data = EnrichmentService.new.enrich(
    #   ip_address: session.page_views.last&.ip_address,
    #   email: session.email
    # )
    #
    # session.update!(
    #   email: enrichment_data[:email],
    #   company: enrichment_data[:company],
    #   linkedin_url: enrichment_data[:linkedin_url],
    #   enriched_at: Time.current
    # )

    Rails.logger.info("[ProspectEnrichmentJob] Enrichment complete for #{session.visitor_id}")
  rescue ActiveRecord::RecordNotFound
    Rails.logger.warn("[ProspectEnrichmentJob] Session not found: #{visitor_session_id}")
  rescue StandardError => e
    Rails.logger.error("[ProspectEnrichmentJob] Failed: #{e.message}")
    raise
  end
end
