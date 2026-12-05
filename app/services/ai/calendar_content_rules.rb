# frozen_string_literal: true

module Ai
  # Who may change what a calendar event says, shared by AvatarToolRegistry and
  # AvatarTools. An event with a social account publishes its content, so this
  # holds to the rules CalendarEventsController applies to the same change.
  class CalendarContentRules
    def initialize(user:)
      @user = user
    end

    # Why the user may not replace the event's content, or nil.
    def problem(event, content)
      return if content.to_s == event.content.to_s
      unless CalendarEventPolicy.new(@user, event).update?
        return "You can only change the content of your own calendar events, unless you are a workspace admin."
      end

      publishing_problem(event) if event.auto_publish?
    end

    private

    def publishing_problem(event)
      return "This post is being published. Wait a moment, then try again." if event.status_publishing?
      return "This post is already live. Its content cannot change." if event.status_published?

      account = event.social_account
      return "You cannot change posts for #{account.name}." unless account.usable_by?(@user)

      "The person who created this event cannot post as #{account.name}." unless account.usable_by?(event.user)
    end
  end
end
