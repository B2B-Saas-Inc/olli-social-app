# frozen_string_literal: true

module Goals
  # "Next for you" (spec 9.3): a few specific things to do, each with one
  # button. What waits on the person comes first, then what has a date, then
  # habits; within each, the order of the spec's table. Failures are not
  # actions: they stay in the Dashboard's Needs attention.
  class NextActions
    LIMIT = 3
    RECENT = 30.days

    # [id, tier, who]: tier 1 waits on the person, 2 has a date, 3 is a habit.
    RULES = [
      [:approvals, 1, :admin], [:held_drafts, 1, :admin], [:join_request, 1, :anyone],
      [:streak_at_risk, 2, :anyone], [:company_post, 2, :admin], [:goal_behind, 2, :anyone],
      [:schedule_draft, 3, :anyone], [:reshare, 3, :anyone], [:second_campaign, 3, :admin], [:invite, 3, :admin]
    ].freeze

    def initialize(workspace, user, at: Time.current)
      @workspace = workspace
      @user = user
      @at = at
      @activity = Activity.new(workspace, user)
      @admin = user.admin_of?(workspace)
    end

    def call(limit: LIMIT)
      RULES.sort_by.with_index { |(_, tier), index| [tier, index] }
                   .lazy.filter_map { |id, _, who| send(id) if who == :anyone || @admin }
                        .first(limit)
    end

    private

    def action(id, title, reason, cta_label, page, params = {}, points_hint: nil)
      { id: id, title: title, reason: reason, cta_label: cta_label, target: { page: page, params: params },
        points_hint: points_hint }
    end

    def flags = @flags ||= FeatureFlagService.flags_for(workspace: @workspace, user: @user)
    def on?(flag) = flags[flag.to_s] == true

    def approvals
      return unless on?(:feed)

      count = @workspace.feed_items.pending.count
      return if count.zero?

      action("approvals", "Review #{Words.count(count, "item")} waiting for approval",
             "#{count == 1 ? "It stays" : "They stay"} out of the Feed until an admin approves #{count == 1 ? "it" : "them"}.",
             "Review", "feed", { tab: "approvals" })
    end

    def held_drafts
      count = @workspace.drafts.waiting_for_approval.count
      return if count.zero?

      title = count == 1 ? "Approve the draft an automation wrote" : "Approve #{Words.number(count)} drafts automations wrote"
      action("held_drafts", title, "#{count == 1 ? "It is" : "They are"} held for approval and will not post until approved.",
             "Open drafts", "drafts", points_hint: "+#{Points::Ledger::PUBLISHED} points when it publishes")
    end

    def join_request
      request = @activity.open_requests.order(created_at: :desc).first
      return unless request

      by = request.submitted_by&.display_name.presence || "A teammate"
      action("join_request", "Join the open amplification request", "#{by} asked for help with a post #{ago(request.created_at)}.",
             "Join", "amplification", { id: request.id }, points_hint: "Up to +3 points")
    end

    def streak_at_risk
      streak = Streak.new(@workspace, @user, at: @at)
      period = Period.new(@workspace, at: @at)
      return if streak.this_week_counted? || streak.current_weeks.zero? || period.days_left("week") > 3

      action("streak_at_risk", "Publish one post by Sunday to keep your streak",
             "You have posted #{Words.count(streak.current_weeks, "week")} in a row, and this week has none yet.",
             "Write a post", "compose", points_hint: "+#{Points::Ledger::PUBLISHED} points when it publishes")
    end

    def company_post
      pages = @workspace.social_accounts.status_active.where(account_type: "organization")
      return if pages.none?

      upcoming = @workspace.calendar_events.where(social_account_id: pages.select(:id))
      return if upcoming.status_scheduled.exists?(scheduled_for: @at..(@at + 7.days))

      last = upcoming.where(scheduled_for: ..@at).maximum(:scheduled_for)
      recent = upcoming.status_published.where(scheduled_for: (@at - RECENT)..@at).count
      reason = [last ? "Nothing is scheduled after #{Words.short_date(last.in_time_zone(@workspace.tz))}." : "Nothing is scheduled.",
                "#{@workspace.name}'s pages have had #{Words.count(recent, "post")} in the last 30 days."].join(" ")
      action("company_post", "Write a company post for next week", reason, "Write it", "compose", { accounts: "company" },
             points_hint: "+#{Points::Ledger::PUBLISHED} points when it publishes")
    end

    def goal_behind
      goal = Goal.for_person(@workspace, @user).active.order(:created_at)
                 .find { |candidate| Progress.new(candidate, period: Period.new(@workspace, at: @at), activity: @activity).behind? }
      return unless goal

      progress = Progress.new(goal, period: Period.new(@workspace, at: @at), activity: @activity)
      page, label = { "publish_posts" => ["compose", "Write a post"], "join_amplifications" => ["amplification", "Open requests"],
                      "reach_impressions" => ["compose", "Write a post"] }.fetch(goal.kind)
      action("goal_behind", "#{goal.sentence(at: @at)}: behind",
             "#{progress.progress.to_fs(:delimited)} of #{goal.target.to_fs(:delimited)}, with #{Words.count(progress.days_left, "day")} left.",
             label, page, { goal: goal.id })
    end

    def schedule_draft
      count = @workspace.drafts.by_user(@user.id).unscheduled.count
      return if count.zero?

      title = count == 1 ? "Schedule your draft" : "Schedule one of your #{Words.number(count)} drafts"
      action("schedule_draft", title, count == 1 ? "It has no publish time yet." : "None of them has a publish time yet.", "Open drafts", "drafts",
             points_hint: "+#{Points::Ledger::PUBLISHED} points when it publishes")
    end

    def reshare
      return unless on?(:feed)

      item = unused_feed_items.first
      return unless item

      action("reshare", "Reshare a post from the feed", "#{item.title.presence || item.site_name || "An approved item"} is ready to share.",
             "Open feed", "feed", { item: item.id }, points_hint: "+#{Points::Ledger::PUBLISHED} points when it publishes")
    end

    def second_campaign
      active = @workspace.campaigns.status_active
      return if active.count >= 2

      reason = if active.one? then "#{active.first.title} is the only campaign, so every prompt comes from one brief."
               else "No campaign is active, so prompts have no brief to come from."
               end
      action("second_campaign", active.one? ? "Add a second campaign" : "Start a campaign", reason, "New campaign", "campaigns", { new: "1" })
    end

    def invite
      count = @workspace.workspace_memberships.active_members.count
      return if count >= 3

      reason = count == 1 ? "You are the only member." : "The workspace has #{Words.count(count, "member")}."
      action("invite", "Invite a teammate", "#{reason} Amplification needs people to answer requests.", "Invite", "settings", { tab: "team" })
    end

    # Approved in the last two weeks, from someone else, and not yet in one of
    # the person's drafts or posts.
    def unused_feed_items
      used = lambda { |table|
        "EXISTS (SELECT 1 FROM #{table} WHERE #{table}.workspace_id = feed_items.workspace_id " \
          "AND #{table}.user_id = #{ActiveRecord::Base.connection.quote(@user.id)} " \
          "AND #{table}.content LIKE '%' || feed_items.url || '%')"
      }
      @workspace.feed_items.approved.where(approved_at: 14.days.ago(@at)..)
                .where("feed_items.submitted_by_id IS DISTINCT FROM ?", @user.id)
                .where.not(used.call("drafts")).where.not(used.call("calendar_events"))
                .order(Arel.sql("feed_items.pinned_at DESC NULLS LAST, feed_items.approved_at DESC"))
    end

    def ago(time)
      days = ((@at - time) / 1.day).floor
      return "today" if days.zero?

      days == 1 ? "yesterday" : "#{Words.number(days)} days ago"
    end
  end
end
