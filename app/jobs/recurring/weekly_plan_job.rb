# frozen_string_literal: true

module Recurring
  # Every hour: queues this week's plan for each person who turned on their
  # weekly plan, once it is Monday from WeeklyPlan::PLAN_HOUR where their
  # workspace is, agents are on there, and the week has no plan yet. A plan
  # stopped by the agent switches or the day's budget is tried again the next
  # hour; one that failed is not.
  class WeeklyPlanJob < ApplicationJob
    queue_as :low_priority

    def perform(now = Time.current)
      opted_in.find_each do |membership|
        workspace = membership.workspace
        next unless Agents::WeeklyPlan.due?(workspace, now)
        next unless Agents::Control.allowed?(Agents::Planner.agent_name, workspace)

        week = Agents::WeeklyPlan.week_of(workspace, now)
        next if Agents::WeeklyPlan.planned?(workspace, membership.user, week)

        Agents::Planner.queue(workspace: workspace, user: membership.user, week_of: week, trigger: "schedule")
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { membership_id: membership.id })
      end
    end

    private

    def opted_in
      WorkspaceMembership.active_members.includes(:workspace, :user)
                         .where("agent_settings -> 'weekly_plan' ->> 'enabled' = 'true'")
    end
  end
end
