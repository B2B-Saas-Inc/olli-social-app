# frozen_string_literal: true

module Ai
  # Scheduling a draft from the avatar (spec 8.5, 13.3). It prepares the post
  # like publish_draft and waits for the same confirmation; the time can be
  # "next_open_slot". A time outside the posting windows is refused or, under
  # the warn policy, shown to the person before they confirm.
  module ScheduledPublishing
    NEXT_OPEN_SLOT = "next_open_slot"

    SCHEDULE_DRAFT_DESCRIPTION = "Prepare a saved draft to be scheduled on a connected LinkedIn, X, Facebook or " \
                                 "Instagram account. Give scheduled_for (ISO 8601) or at: \"next_open_slot\" for the " \
                                 "first open posting slot. If the time is outside the workspace's posting windows, " \
                                 "the result says so: tell the user before they confirm. Nothing is scheduled until " \
                                 "confirm_publish succeeds; ask them to reply \"confirm\"."

    # input: :draft_id, :scheduled_for or :at, and optionally :social_account_id
    # and :media_asset_id or :media_asset_ids.
    def schedule_draft(input)
      requested = input[:at].presence || input[:scheduled_for].presence
      return failure("Give scheduled_for (ISO 8601) or at: \"#{NEXT_OPEN_SLOT}\".") unless requested

      publish_draft(input.merge(schedule: requested.to_s))
    end

    private

    # [time, nil] or [nil, failure] for a requested time and the chosen account.
    def scheduled_at(requested, account)
      if requested == NEXT_OPEN_SLOT
        slot = ::Posting::Slots.new(workspace: @workspace, account_ids: [account.id], author: @user).next_slot
        return [nil, failure("There is no open posting slot for #{describe(account)} in the next four weeks.")] unless slot

        return [slot[:at], nil]
      end
      [composer.parse_time(requested), nil]
    rescue Social::Composer::Invalid => e
      [nil, failure(e.message)]
    end

    # The schedule fields for the pending post ({} to publish now), or a failure
    # when the posting-window policy refuses the time.
    def schedule_fields(requested, account)
      return [{}, nil] unless requested

      at, problem = scheduled_at(requested, account)
      return [nil, problem] if problem

      warning = ::Posting::WindowCheck.new(workspace: @workspace, user: @user).call(times: [at], account_ids: [account.id])
      [{ "scheduled_for" => at.iso8601, "window_warning" => warning&.dig(:message),
         "next_open_slot" => (true if requested == NEXT_OPEN_SLOT) }.compact, nil]
    rescue ::Posting::WindowCheck::Refused => e
      [nil, failure(e.message, code: e.code)]
    end

    def prepared_message(account, fields)
      return scheduled_message(account, fields) if fields.any?

      "Nothing has been published. The post to #{describe(account)} is shown to the user under " \
        "your reply. Ask them to reply \"publish\" to send it, and end your turn."
    end

    # Sends a confirmed post now, or schedules it for its time. The window check
    # runs again, since the policy may have changed since it was prepared.
    def deliver(account, post, items)
      sender = composer
      event = sender.call(account_ids: [account.id], content: post["content"], media_items: items, scheduled_for: post["scheduled_for"],
                          campaign: post["campaign_id"] && @workspace.campaigns.find_by(id: post["campaign_id"]),
                          versions: thread_version(account, post["replies"])).first
      ::Posting::Telemetry.next_slot_used("avatar", workspace: @workspace, user: @user) if post["next_open_slot"]
      post["scheduled_for"] ? scheduled_success(event, account, sender.warnings) : success(event, account)
    rescue ::Posting::WindowCheck::Refused => e
      failure(e.message, code: e.code)
    end

    def scheduled_message(account, fields)
      text = "Nothing has been scheduled. The post to #{describe(account)} for #{local_time(fields["scheduled_for"])} " \
             "is shown to the user under your reply."
      text += " #{fields["window_warning"]} Tell the user this before they confirm." if fields["window_warning"]
      "#{text} Ask them to reply \"confirm\" to schedule it, and end your turn."
    end

    def scheduled_success(event, account, warnings)
      {
        success: true,
        account: summary(account),
        calendar_event: { id: event.id, status: event.status, scheduled_for: event.scheduled_for.iso8601 },
        warnings: warnings.presence,
        message: "Scheduled for #{local_time(event.scheduled_for)} on #{describe(account)}."
      }.compact
    end

    def local_time(time)
      time = Time.zone.parse(time.to_s) unless time.respond_to?(:in_time_zone)
      local = time.in_time_zone(@workspace.tz)
      "#{local.strftime("%a %-d %b %Y at %-I:%M %p")} (#{@workspace.tz.tzinfo.name})"
    end
  end
end
