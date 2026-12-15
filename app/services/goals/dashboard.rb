# frozen_string_literal: true

module Goals
  # Everything the Dashboard's new blocks need, in one call (spec 10, 12.4):
  # Needs attention, the first next action, the streak, goals, items ready to
  # share and the last 30 days.
  class Dashboard
    READY_LIMIT = 3
    FAILED_WINDOW = 14.days

    def initialize(workspace, user, at: Time.current)
      @workspace = workspace
      @user = user
      @at = at
      @activity = Activity.new(workspace, user)
    end

    def as_json(*)
      period = Period.new(@workspace, at: @at)
      {
        needs_attention: needs_attention,
        next_action: NextActions.new(@workspace, @user, at: @at).call(limit: 1).first,
        streak: Streak.new(@workspace, @user, at: @at).as_json,
        goals: Goal.for_person(@workspace, @user).active.order(:created_at)
                   .map { |goal| Progress.new(goal, period: period, activity: @activity).tap(&:record_met).as_json },
        ready_to_share: ready_to_share,
        last_30_days: last_30_days
      }
    end

    private

    # Failed posts (the person's own; an admin sees the workspace's), unscheduled
    # drafts and open amplification requests they have not joined.
    def needs_attention
      { failed_posts: failed_posts, drafts: drafts, open_requests: open_requests }
    end

    def failed_posts
      scope = @workspace.calendar_events.status_failed.where(updated_at: FAILED_WINDOW.ago(@at)..)
      scope = scope.where(user_id: @user.id) unless @user.admin_of?(@workspace)
      scope.order(updated_at: :desc).limit(5).map do |event|
        { id: event.id, platform: event.platform, content: event.content.to_s.truncate(280), error: event.publish_error,
          failed_at: event.updated_at.iso8601 }
      end
    end

    def drafts
      scope = @workspace.drafts.by_user(@user.id).unscheduled
      { count: scope.count, newest_saved_at: scope.maximum(:updated_at)&.iso8601 }
    end

    def open_requests
      @activity.open_requests.includes(:submitted_by).order(created_at: :desc).limit(3).map do |request|
        { id: request.id, platform: request.platform, content: request.content_preview.to_s.truncate(200),
          submitted_by: request.submitted_by&.display_name, created_at: request.created_at.iso8601 }
      end
    end

    # Pinned first, then the newest approved items no automation has used.
    def ready_to_share
      return [] unless FeatureFlagService.flags_for(workspace: @workspace, user: @user)["feed"] == true

      automated = AutomationRun.where.not(feed_item_id: nil).select(:feed_item_id)
      pinned = @workspace.feed_items.with_attached_image.approved.where.not(pinned_at: nil).order(pinned_at: :desc).limit(READY_LIMIT).to_a
      rest = @workspace.feed_items.with_attached_image.approved.where(pinned_at: nil).where.not(id: automated).newest_first
                       .limit(READY_LIMIT - pinned.size).to_a
      (pinned + rest).first(READY_LIMIT).map do |item|
        { id: item.id, url: item.url, title: item.title, body_text: item.body_text.to_s.truncate(280),
          site_name: item.site_name, image_path: image_path(item), source_type: item.source_type,
          pinned: item.pinned_at.present?, approved_at: item.approved_at&.iso8601 }
      end
    end

    def image_path(item)
      "/v1/workspaces/#{item.workspace_id}/feed_items/#{item.id}/image" if item.image.attached?
    end

    def last_30_days
      range = 30.days.ago(@at)..@at
      {
        content_published: @workspace.calendar_events.status_published.where(scheduled_for: range).count,
        active_campaigns: @workspace.campaigns.status_active.count,
        active_members: @workspace.workspace_memberships.active_members.count
      }
    end
  end
end
