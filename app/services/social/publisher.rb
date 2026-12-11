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

    def initialize(event)
      @event = event
    end

    def call
      account = @event.social_account
      blocked = blocked_reason(account)
      return fail!(blocked, from: :publishing) if blocked

      result = ADAPTERS.fetch(account.platform).constantize.new(@event).publish
      return true if @event.status_processing?

      record_success(result)
    rescue StandardError => e
      message = ErrorMessage.from(e)
      message += " Check the account before retrying, the post may already be live." if e.is_a?(Faraday::TimeoutError)
      Rails.logger.error("[Social::Publisher] CalendarEvent #{@event.id}: #{e.class}: #{message}")
      Rails.error.report(e, handled: true, context: { user_id: @event.user_id, feature: "social_publish" })
      fail!(message, from: :publishing)
    end

    def fail!(message, from:)
      changed = CalendarEvent.where(id: @event.id, status: from)
                             .update_all(status: CalendarEvent.statuses[:failed], publish_error: message,
                                         updated_at: Time.current)
      if changed == 1
        announce
        notify_failure(message)
      end
      false
    end

    private

    def blocked_reason(account)
      return "The social account for this post was removed." unless account
      return "#{account.name} is disconnected. Reconnect it, then retry." unless account.connected?
      return "You no longer have permission to post as #{account.name}." unless account.usable_by?(@event.user)
      return "This workspace is suspended." if @event.workspace.suspended?

      problems = PostRules.errors(account.platform, @event.content, @event.media_assets,
                                  replies: @event.thread_replies, workspace: @event.workspace,
                                  link_settings: @event.link_settings)
      return problems.join(" ") if problems.any?

      XDuplicate::MESSAGE if account.platform == "twitter" && XDuplicate.sent_elsewhere?(@event)
    end

    def record_success(result)
      attributes = { status: CalendarEvent.statuses[:published], external_post_id: result.fetch(:id),
                     external_post_url: result[:url], published_at: Time.current, publish_error: nil,
                     updated_at: Time.current }
      attributes[:linkedin_post_id] = result[:id] if @event.platform == "linkedin"
      # update_all: the post is live, so no validation may undo recording it.
      CalendarEvent.where(id: @event.id).update_all(attributes)
      announce
      after_success
      true
    end

    def announce
      BroadcastService.announce_activity(workspace_id: @event.workspace_id, event_type: "calendar_event_updated",
                                         id: @event.id)
    end

    # Nothing here may turn a published post into a failed one.
    def after_success
      PosthogService.track_post_published(user: @event.user, workspace: @event.workspace, platform: @event.platform)
      Points::Ledger.new.post_published(@event.reload)
      Goals::PublishedJob.perform_later(@event.id)
      Feed::SyncPostJob.perform_later(@event.id)
      LinkedinSyncJob.set(wait: 5.minutes).perform_later(@event.workspace_id) if @event.platform == "linkedin"
    rescue StandardError => e
      Rails.logger.warn("[Social::Publisher] Follow-up failed for CalendarEvent #{@event.id}: #{e.class}")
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
