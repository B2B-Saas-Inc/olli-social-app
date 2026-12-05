# frozen_string_literal: true

module Ai
  # What the avatar may do to an existing calendar event, shared by
  # AvatarToolRegistry and AvatarTools. These are the rules
  # CalendarEventsController applies to the same request. An occurrence of a
  # series is treated as the endpoint's "this" scope.
  class CalendarEventRules
    def initialize(workspace:, user:, event:)
      @workspace = workspace
      @user = user
      @event = event
    end

    # Why the user may not make these changes, or nil.
    def update_problem(changes)
      return not_yours("change") unless policy.update?
      return Social::EventEdit::BEING_PUBLISHED if @event.status_publishing?

      live_occurrence_problem(changes) || edit(changes).problem
    end

    # What to save once update_problem is nil.
    def changes_to_save(changes)
      edit(changes).attributes
    end

    # Why the user may not delete the event, or nil.
    def delete_problem
      return not_yours("delete") unless policy.destroy?

      Social::EventEdit::BEING_PUBLISHED if @event.status_publishing?
    end

    private

    def policy
      CalendarEventPolicy.new(@user, @event)
    end

    def edit(changes)
      Social::EventEdit.new(workspace: @workspace, user: @user, event: @event, changes: changes)
    end

    def not_yours(action)
      "You can only #{action} your own calendar events, unless you are a workspace admin."
    end

    # The endpoint leaves a sent occurrence of a series with the title it went
    # out under.
    def live_occurrence_problem(changes)
      return unless @event.recurrence_series_id && @event.publication_locked?
      return if changes[:title].nil? || changes[:title] == @event.title

      "This post is already live. Its title cannot change."
    end
  end
end
