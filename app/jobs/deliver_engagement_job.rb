# frozen_string_literal: true

class DeliverEngagementJob < ApplicationJob
  queue_as :integrations

  def perform(id)
    # Atomic fence before the network write. A timeout or dead worker must never replay it.
    return unless ScheduledEngagement.due.where(id: id).update_all(status: "sending", updated_at: Time.current) == 1

    action = ScheduledEngagement.find_by(id: id)
    return unless action

    event = action.calendar_event
    if !action.permitted? || event.published_at + action.delay_minutes.minutes < Social::Dispatcher::MISSED_AFTER.ago
      action.update!(status: "failed")
      return
    end

    Social::EngagementDelivery.new(actor: action.actor, post: event.external_post_id, kind: action.kind, body: action.body).call
    action.update!(status: "sent")
  rescue StandardError => e
    raise unless action

    Rails.logger.warn("[DeliverEngagementJob] #{id}: #{e.class}")
    action.update!(status: "unconfirmed")
  end
end
