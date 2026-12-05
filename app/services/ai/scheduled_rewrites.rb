# frozen_string_literal: true

module Ai
  # New text for a post already scheduled to publish. SocialPublishing holds it
  # until the user confirms, like a new post.
  module ScheduledRewrites
    CHANGED_SINCE_PREVIEW = "That scheduled post changed after you saw the new text, so nothing was saved. " \
                            "Prepare the change again."

    # Holds new text for a publishing event, and anything changed with it, until
    # the user confirms. The caller has checked that they may change it.
    def prepare_rewrite(event, attrs)
      proposed = @workspace.calendar_events.find(event.id)
      proposed.assign_attributes(attrs)
      return { success: false, errors: proposed.errors.full_messages } unless proposed.valid?
      return failure(SocialPublishing::NEEDS_CONVERSATION) unless @pending

      account = proposed.social_account
      content = proposed.content.to_s
      return failure(Social::XDuplicate::MESSAGE) if repeats_a_prepared_x_post?(account, content)

      @pending.add("kind" => "rewrite", "event_id" => event.id, "account_id" => account.id, "content" => content,
                   "previous_content" => event.content.to_s, "changes" => attrs.stringify_keys)

      {
        success: true,
        saved: false,
        confirmation_required: true,
        account: summary(account),
        preview: { content: content },
        message: "Nothing has changed yet. The new text for the post to #{describe(account)} is shown to the " \
                 "user under your reply. Ask them to reply \"confirm\" to save it, and end your turn."
      }
    end

    private

    # Saves confirmed new text, unless the event changed since it was shown.
    def save_rewrite(post)
      event = @workspace.calendar_events.find_by(id: post["event_id"])
      return failure("That scheduled post was removed.") unless event

      # Locked, so the post cannot start sending between the checks and the save.
      event.with_lock do
        next failure(CHANGED_SINCE_PREVIEW) unless unchanged_since_preview?(event, post)

        rules = CalendarEventRules.new(workspace: @workspace, user: @user, event: event)
        problem = rules.update_problem(post["changes"].symbolize_keys)
        next failure(problem) if problem
        next failure(event.errors.full_messages.to_sentence) unless event.update(post["changes"])

        rewritten(event)
      end
    end

    def unchanged_since_preview?(event, post)
      event.social_account_id == post["account_id"] && event.content.to_s == post["previous_content"]
    end

    def rewritten(event)
      account = event.social_account
      after = if event.status_failed?
                "It stays failed until you retry it from the calendar."
              else
                "It publishes #{time_of(event)}."
              end

      {
        success: true,
        saved: true,
        event: { id: event.id, status: event.status, scheduled_for: event.scheduled_for },
        message: "Saved the new text for the post to #{describe(account)}. #{after}"
      }
    end
  end
end
