# frozen_string_literal: true

module Social
  # Sends one claimed calendar event to its network and records what happened.
  # Its methods are commands that report whether they acted, not predicates.
  # rubocop:disable Naming/PredicateMethod
  class Publisher
    ADAPTERS = {
      "linkedin" => "Social::Publishers::Linkedin",
      "youtube" => "Social::Publishers::Youtube",
      "bluesky" => "Social::Publishers::Bluesky",
      "threads" => "Social::Publishers::Threads",
      "twitter" => "Social::Publishers::Twitter",
      "facebook" => "Social::Publishers::Facebook",
      "instagram" => "Social::Publishers::Instagram"
    }.freeze

    # Run after a post goes live, each on its own. Nothing here may turn a
    # published post into a failed one.
    FOLLOW_UPS = {
      analytics: ->(event) { PosthogService.track_post_published(user: event.user, workspace: event.workspace, platform: event.platform) },
      points: ->(event) { Points::Ledger.new.post_published(event) },
      goals: ->(event) { Goals::PublishedJob.perform_later(event.id) },
      feed: ->(event) { Feed::SyncPostJob.perform_later(event.id) },
      linkedin_sync: ->(event) { LinkedinSyncJob.set(wait: 5.minutes).perform_later(event.workspace_id) if event.platform == "linkedin" },
      agents: ->(event) { Agents::Events.emit("post_published", workspace_id: event.workspace_id, user_id: event.user_id) }
    }.freeze

    def initialize(event)
      @event = event
    end

    def call
      account = @event.social_account
      blocked_code, blocked = blocked_reason(account)
      return fail!(blocked, from: :publishing, code: blocked_code) if blocked

      result = ADAPTERS.fetch(account.platform).constantize.new(@event).publish
      return true if @event.status_processing?

      record_success(result)
    rescue Publishers::NotReady
      # The network is still preparing the post; the job checks again later.
      raise
    rescue StandardError => e
      message = ErrorMessage.from(e)
      message += " Check the account before retrying, the post may already be live." if e.is_a?(Faraday::TimeoutError)
      Rails.logger.error("[Social::Publisher] CalendarEvent #{@event.id}: #{e.class}: #{message}")
      Rails.error.report(e, handled: true, context: { user_id: @event.user_id, feature: "social_publish" })
      fail!(message, from: :publishing, code: error_code_for(e))
    end

    # scheduled_for: fail the post only if it still has this time, so one
    # rescheduled after it was read as missed keeps its new time.
    def fail!(message, from:, code: "publish_failed", scheduled_for: nil)
      scope = CalendarEvent.where(id: @event.id, status: from)
      scope = scope.where(scheduled_for: scheduled_for) if scheduled_for
      changed = scope.update_all(status: CalendarEvent.statuses[:failed], publish_error: message, updated_at: Time.current)
      if changed == 1
        announce
        notify_failure(message)
        Webhooks::Emitter.post_event("post.failed", @event, error_code: code)
      end
      false
    end

    # Everything that follows a post going live, for every network: the
    # synchronous publishers above and YouTube once processing finishes. Call
    # it only from the update that moved the post to published, so it runs
    # once per post. Each follow-up is separate: one that fails is reported
    # and the others still run.
    def published!
      announce
      event = @event.reload
      Webhooks::Emitter.post_event("post.published", event)
      FOLLOW_UPS.each do |name, follow_up|
        follow_up.call(event)
      rescue StandardError => e
        Rails.logger.warn("[Social::Publisher] Follow-up #{name} failed for CalendarEvent #{event.id}: #{e.class}")
        Rails.error.report(e, handled: true, context: { calendar_event_id: event.id, follow_up: name, feature: "social_publish" })
      end
    end

    private

    # [code, message] for the first reason this post cannot be sent, or nil.
    def blocked_reason(account)
      return ["account_removed", "The social account for this post was removed."] unless account
      return ["account_disconnected", "#{account.name} is disconnected. Reconnect it, then retry."] unless account.connected?
      return ["permission_denied", "You no longer have permission to post as #{account.name}."] unless account.usable_by?(@event.user)
      return ["workspace_suspended", "This workspace is suspended."] if @event.workspace.suspended?

      problems = PostRules.errors(account.platform, @event.content, @event.media_assets,
                                  replies: @event.thread_replies, workspace: @event.workspace,
                                  link_settings: @event.link_settings)
      return ["invalid_post", problems.join(" ")] if problems.any?

      ["duplicate_post", XDuplicate::MESSAGE] if account.platform == "twitter" && XDuplicate.sent_elsewhere?(@event)
    end

    def error_code_for(error)
      case error
      when PublishError then "publish_rejected"
      when Faraday::TimeoutError, Faraday::ConnectionFailed then "network_timeout"
      when Faraday::Error then "provider_rejected"
      else "unexpected_error"
      end
    end

    def record_success(result)
      attributes = { status: CalendarEvent.statuses[:published], external_post_id: result.fetch(:id),
                     external_post_url: result[:url], published_at: Time.current, publish_error: nil,
                     updated_at: Time.current }
      attributes[:linkedin_post_id] = result[:id] if @event.platform == "linkedin"
      # update_all: the post is live, so no validation may undo recording it.
      # Only the change to published runs the follow-ups, so they run once; a
      # post already recorded as published is left as it is.
      first = CalendarEvent.where(id: @event.id).where.not(status: :published).update_all(attributes) == 1
      published! if first
      true
    end

    def announce
      BroadcastService.announce_activity(workspace_id: @event.workspace_id, event_type: "calendar_event_updated",
                                         id: @event.id)
    end

    def notify_failure(message)
      name = PostRules::NAMES.fetch(@event.platform, "social")
      NotificationService.new(workspace: @event.workspace).notify(
        user: @event.user,
        title: "#{name} post failed to publish",
        notification_type: "content_failed",
        body: "\"#{@event.title}\" was not published: #{message}",
        link: "/calendar",
        metadata: { calendar_event_id: @event.id }
      )
    rescue StandardError => e
      Rails.logger.error("[Social::Publisher] Could not notify for CalendarEvent #{@event.id}: #{e.class}")
    end
  end
  # rubocop:enable Naming/PredicateMethod
end
