# frozen_string_literal: true

class EnrichmentWebhookJob < ApplicationJob
  queue_as :enrichment

  def perform(payload:, provider:)
    email = payload["email"]
    visitor_id = payload["visitor_id"]

    session = find_session(email, visitor_id)
    unless session
      Rails.logger.info("[EnrichmentWebhookJob] No matching visitor session for email=#{email} visitor_id=#{visitor_id}")
      return
    end

    session.update!(
      email: email.presence || session.email,
      company: payload["company"].presence || session.company,
      linkedin_url: payload["linkedin_url"].presence || session.linkedin_url,
      job_title: payload["job_title"].presence || session.job_title,
      enriched_at: Time.current,
      enrichment_provider: provider,
      enrichment_data: (session.enrichment_data || {}).merge(payload.except("email", "visitor_id"))
    )

    Rails.logger.info("[EnrichmentWebhookJob] Enriched visitor session #{session.id} via #{provider}")
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("[EnrichmentWebhookJob] Failed to update session: #{e.message}")
  rescue StandardError => e
    Rails.logger.error("[EnrichmentWebhookJob] Unexpected error: #{e.class} - #{e.message}")
    raise
  end

  private

  def find_session(email, visitor_id)
    if email.present?
      VisitorSession.find_by(email: email)
    elsif visitor_id.present?
      VisitorSession.find_by(visitor_id: visitor_id)
    end
  end
end
