# frozen_string_literal: true

module Social
  # Moves due posts from scheduled to publishing exactly once. A post is never
  # retried automatically: a lost response can mean it already went out.
  # Its methods are commands that report whether they acted, not predicates.
  # rubocop:disable Naming/PredicateMethod
  class Dispatcher
    # Older than this, a post that never went out is reported, not sent late.
    MISSED_AFTER = 6.hours
    # A send that started this long ago and never finished died mid-flight.
    STUCK_AFTER = 15.minutes
    # A queued send that nothing picked up is queued again.
    REQUEUE_AFTER = 1.hour

    MISSED_MESSAGE = "This post was not sent at its scheduled time. Reschedule it or retry to send it now."
    STUCK_MESSAGE = "Publishing was interrupted. Check the account before retrying, the post may already be live."

    def self.publish_now(event)
      return false unless claim(event.id)

      announce(event)
      PublishSocialPostJob.perform_later(event.id)
      true
    end

    # Called by the job. True for exactly one caller per claim.
    def self.start(event_id)
      CalendarEvent.where(id: event_id, status: :publishing, publish_started_at: nil)
                   .update_all(publish_started_at: Time.current, updated_at: Time.current) == 1
    end

    def self.dispatch_due(now: Time.current)
      recover(now)
      CalendarEvent.where(platform: "youtube", status: :processing, updated_at: ..(now - 2.minutes)).find_each do |event|
        claimed = CalendarEvent.where(id: event.id, status: :processing, updated_at: event.updated_at).update_all(updated_at: now)
        YoutubeProcessingJob.perform_later(event.id) if claimed == 1
      end

      due = CalendarEvent.status_scheduled.where.not(social_account_id: nil).where(scheduled_for: ..now)
      due.find_each do |event|
        if event.scheduled_for < now - MISSED_AFTER
          Publisher.new(event).fail!(MISSED_MESSAGE, from: :scheduled, code: "missed_schedule")
        else
          publish_now(event)
        end
      end
    end

    def self.claim(event_id)
      CalendarEvent.where(id: event_id, status: :scheduled)
                   .where.not(social_account_id: nil)
                   .update_all(status: CalendarEvent.statuses[:publishing], publish_started_at: nil,
                               publish_error: nil, updated_at: Time.current) == 1
    end

    def self.recover(now)
      publishing = CalendarEvent.status_publishing.where.not(social_account_id: nil)

      publishing.where(publish_started_at: ...(now - STUCK_AFTER)).find_each do |event|
        Publisher.new(event).fail!(STUCK_MESSAGE, from: :publishing, code: "interrupted")
      end

      publishing.where(publish_started_at: nil, updated_at: ...(now - REQUEUE_AFTER)).find_each do |event|
        event.update_columns(updated_at: now)
        PublishSocialPostJob.perform_later(event.id)
      end
    end

    def self.announce(event)
      BroadcastService.announce_activity(workspace_id: event.workspace_id, event_type: "calendar_event_updated",
                                         id: event.id)
    end

    private_class_method :claim, :recover, :announce
  end
  # rubocop:enable Naming/PredicateMethod
end
