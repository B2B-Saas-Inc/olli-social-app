# frozen_string_literal: true

class EnrichmentWebhookJob < ApplicationJob
  queue_as :enrichment

  # pixel_id is optional only so that jobs queued without one can still be
  # deserialized; they are dropped.
  def perform(payload:, provider:, pixel_id: nil)
    pixel = PixelConfig.active.find_by(pixel_id: pixel_id)
    unless pixel
      Rails.logger.warn("[EnrichmentWebhookJob] Dropped: no active pixel for pixel_id=#{pixel_id.inspect}")
      return
    end

    email = payload["email"]
    visitor_id = payload["visitor_id"]

    session = find_session(pixel.workspace_id, email, visitor_id)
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
      enrichment_data: (session.enrichment_data || {}).merge(payload.except("email", "visitor_id", "pixel_id"))
    )

    Rails.logger.info("[EnrichmentWebhookJob] Enriched visitor session #{session.id} via #{provider}")
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("[EnrichmentWebhookJob] Failed to update session: #{e.message}")
  rescue StandardError => e
    Rails.logger.error("[EnrichmentWebhookJob] Unexpected error: #{e.class} - #{e.message}")
    raise
  end

  private

  # visitor_id is unique only within a workspace, and email not at all.
  def find_session(workspace_id, email, visitor_id)
    sessions = VisitorSession.for_workspace(workspace_id)

    if email.present?
      sessions.find_by(email: email)
    elsif visitor_id.present?
      sessions.find_by(visitor_id: visitor_id)
    end
  end
end
