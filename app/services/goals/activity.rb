# frozen_string_literal: true

module Goals
  # What one person did in a workspace, as goals and streaks count it
  # (spec 9.1, 9.2). Their posts are those they wrote that published; posts an
  # automation made in their name are left out, since the habit is theirs.
  class Activity
    PUBLISHED_AT = "COALESCE(calendar_events.published_at, calendar_events.scheduled_for)"
    IMPRESSIONS = "COALESCE((#{CalendarEvent::METRICS_SQL}->>'impressions')::bigint, " \
                  "(#{CalendarEvent::METRICS_SQL}->>'views')::bigint, 0)".freeze

    def initialize(workspace, user)
      @workspace = workspace
      @user = user
    end

    def posts
      automated = AutomationRun.joins(:automation).where(automations: { workspace_id: @workspace.id })
                               .select(Arel.sql("unnest(automation_runs.calendar_event_ids)"))
      @workspace.calendar_events.status_published.where(user_id: @user.id).where.not(id: automated)
    end

    def posts_in(range)
      posts.where("#{PUBLISHED_AT} BETWEEN ? AND ?", range.begin, range.end)
    end

    # Published times, oldest first.
    def published_times(range)
      posts_in(range).order(Arel.sql(PUBLISHED_AT)).pluck(Arel.sql(PUBLISHED_AT))
    end

    def joins_in(range)
      AmplificationParticipant.joins(:amplification_post)
                              .where(user_id: @user.id, amplification_posts: { workspace_id: @workspace.id })
                              .where(created_at: range)
    end

    # Impressions per post published in the range, largest first.
    def impressions_by_post(range)
      posts_in(range).pluck(Arel.sql(IMPRESSIONS)).map(&:to_i).select(&:positive?).sort.reverse
    end

    # The Mondays (in the workspace's time zone) of weeks with a post, newest first.
    def post_weeks(since: nil)
      zone = ActiveRecord::Base.connection.quote(@workspace.tz.tzinfo.name)
      scope = since ? posts.where("#{PUBLISHED_AT} >= ?", since) : posts
      scope.distinct.pluck(Arel.sql("date_trunc('week', #{PUBLISHED_AT} AT TIME ZONE #{zone})::date"))
           .sort.reverse
    end

    # Open requests from someone else that the person has not joined.
    def open_requests
      joined = AmplificationParticipant.where(user_id: @user.id).select(:amplification_post_id)
      @workspace.amplification_posts.where(created_at: Navigation::Counts::OPEN_REQUEST_WINDOW.ago..)
                .where.not(submitted_by_id: @user.id).where.not(id: joined)
    end
  end
end
