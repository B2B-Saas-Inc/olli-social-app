# frozen_string_literal: true

module Social
  # X does not let an app post the same or substantially similar text from more
  # than one account. This catches identical text, ignoring case and spacing,
  # between X accounts in one workspace.
  module XDuplicate
    # Posts scheduled further apart than this are not compared.
    WINDOW = 30.days

    MESSAGE = "X does not allow the same post from more than one account. " \
              "Change the text, or post it from one account only."

    def self.normalize(text)
      text.to_s.unicode_normalize(:nfc).squish.downcase
    end

    # Whether saving this unsent post would put its text on a second X account,
    # counting what is already queued or live.
    def self.planned_elsewhere?(event)
      others = nearby(event).where(status: %i[scheduled publishing published])
      # Unsent occurrences of the same series move with it when it changes account.
      if event.recurrence_series_id
        siblings = CalendarEvent.status_scheduled.where(recurrence_series_id: event.recurrence_series_id)
        others = others.where.not(id: siblings.select(:id))
      end
      matches?(others, event)
    end

    # Whether sending this post now would repeat one that is live, or that
    # started sending first, on another X account.
    def self.sent_elsewhere?(event)
      started = event.publish_started_at || Time.current
      others = nearby(event).status_published
                            .or(nearby(event).status_publishing.where(publish_started_at: ...started))
      matches?(others, event)
    end

    def self.nearby(event)
      CalendarEvent.where(workspace_id: event.workspace_id, platform: "twitter",
                          scheduled_for: (event.scheduled_for - WINDOW)..(event.scheduled_for + WINDOW))
                   .where.not(id: event.id)
                   .where(social_account_id: SocialAccount.where(workspace_id: event.workspace_id, platform: "twitter")
                                                          .where.not(external_id: event.social_account.external_id)
                                                          .select(:id))
    end

    def self.matches?(events, event)
      text = normalize(event.content)
      events.pluck(:content).any? { |content| normalize(content) == text }
    end

    private_class_method :nearby, :matches?
  end
end
