# frozen_string_literal: true

module Agents
  # A person's weekly plan. Every Monday from PLAN_HOUR, where the workspace
  # is, the planner agent picks a few posts for that person's week, and the
  # orchestrator drafts each one. The drafts wait in the person's Approvals.
  #
  # Only the person turns it on, for themselves, because the posts go out
  # under their name. The settings live in their membership's
  # agent_settings["weekly_plan"]:
  #
  #   { "enabled" => true, "posts" => 2, "platforms" => ["linkedin"] }
  #
  # platforms empty means every network the person can post to and agents
  # can write for.
  module WeeklyPlan
    POSTS = (1..5)
    DEFAULT_POSTS = 2
    PLAN_HOUR = 6
    # Planner runs that don't count as this week's plan, so it is tried again.
    RETRY_STATUSES = %w[halted].freeze

    module_function

    def settings(membership)
      raw = membership.agent_settings.to_h["weekly_plan"].to_h
      { "enabled" => raw["enabled"] == true, "posts" => posts(raw["posts"]),
        "platforms" => Array(raw["platforms"]).map(&:to_s) & Platforms.supported }
    end

    def update!(membership, changes)
      changes = changes.to_h.stringify_keys.slice("enabled", "posts", "platforms")
      problem = invalid(changes)
      raise ArgumentError, problem if problem

      merged = settings(membership).merge(changes.compact)
      merged["enabled"] = ActiveModel::Type::Boolean.new.cast(merged["enabled"]) == true
      merged["posts"] = posts(merged["posts"])
      merged["platforms"] = Array(merged["platforms"]).map(&:to_s).uniq & Platforms.supported
      membership.update!(agent_settings: membership.agent_settings.to_h.merge("weekly_plan" => merged))
      settings(membership)
    end

    def invalid(changes)
      bad_posts = changes.key?("posts") && !POSTS.cover?(changes["posts"].to_s.to_i)
      return "Choose between #{POSTS.min} and #{POSTS.max} posts a week." if bad_posts

      unknown = Array(changes["platforms"]).map(&:to_s) - Platforms.supported
      "Agents can't write for #{unknown.to_sentence} yet." if unknown.any?
    end

    def posts(value)
      number = value.to_s.to_i
      POSTS.cover?(number) ? number : DEFAULT_POSTS
    end

    # Networks the person can post to on an account of their own and agents
    # can write for.
    def available_platforms(membership)
      ::SocialAccount.destinations_for(membership.user, membership.workspace).status_active
                     .where(user_id: membership.user_id).distinct.pluck(:platform) & Platforms.supported
    end

    # The networks this week's plan writes for: the chosen ones the person
    # can still post to, or else every one they can that takes a text post.
    def platforms_for(membership)
      available = available_platforms(membership)
      (settings(membership)["platforms"] & available).presence || (available - Platforms::NEEDS_MEDIA)
    end

    # The Monday of the week +now+ falls in, where the workspace is.
    def week_of(workspace, now = Time.current)
      now.in_time_zone(workspace.tz).to_date.beginning_of_week(:monday)
    end

    # Whether the week should be planned by now: Monday from PLAN_HOUR on.
    def due?(workspace, now = Time.current)
      local = now.in_time_zone(workspace.tz)
      local.monday? && local.hour >= PLAN_HOUR
    end

    # The newest planner run for the person, for +week+ when given.
    def plan_run(workspace, user, week: nil)
      runs = workspace.agent_runs.where(agent: Planner.agent_name, user: user, parent_run_id: nil)
      runs = runs.where("input->>'week_of' = ?", week.iso8601) if week
      runs.order(created_at: :desc).first
    end

    # Whether the person's week has a plan, or one on the way. A plan stopped
    # by the agent switches or the day's budget doesn't count.
    def planned?(workspace, user, week)
      run = plan_run(workspace, user, week: week)
      run.present? && RETRY_STATUSES.exclude?(run.status)
    end
  end
end
