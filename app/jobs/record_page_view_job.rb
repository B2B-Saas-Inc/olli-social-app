# frozen_string_literal: true

class RecordPageViewJob < ApplicationJob
  queue_as :default

  def perform(pixel_id:, visitor_id:, url:, referrer:, user_agent:, ip:)
    pixel = PixelConfig.active.find_by(pixel_id: pixel_id)
    return unless pixel

    referrer_source = ReferrerClassifierService.classify(referrer)

    ActiveRecord::Base.transaction do
      PageView.create!(
        workspace: pixel.workspace,
        pixel_id: pixel_id,
        visitor_id: visitor_id,
        url: url,
        referrer: referrer,
        referrer_source: referrer_source,
        user_agent: user_agent,
        ip_address: ip
      )

      session = VisitorSession.find_or_initialize_by(
        workspace: pixel.workspace,
        visitor_id: visitor_id
      )
      session.page_view_count = (session.page_view_count || 0) + 1
      session.last_seen_at = Time.current
      session.first_seen_at ||= Time.current

      # Prefer social sources — only overwrite if current value is blank/direct/other
      if session.referrer_source.blank? ||
         (ReferrerClassifierService.social?(referrer_source) && %w[direct other].include?(session.referrer_source))
        session.referrer_source = referrer_source
      end

      session.save!
    end
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("[RecordPageViewJob] Failed to record page view: #{e.message}")
  rescue StandardError => e
    Rails.logger.error("[RecordPageViewJob] Unexpected error: #{e.class} - #{e.message}")
    raise
  end
end
