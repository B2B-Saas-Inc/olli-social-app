# frozen_string_literal: true

module Api
  module V1
    # The signed-in person's weekly plan (see Agents::WeeklyPlan): their
    # settings, the networks they can turn on, and their latest plan. Each
    # person only ever sees and changes their own. Only where ai-agents is on.
    class WeeklyPlansController < BaseController
      require_module "ai-agents"

      before_action :authorize_member

      # GET /v1/workspaces/:workspace_id/weekly_plan
      def show
        render_plan
      end

      # PATCH /v1/workspaces/:workspace_id/weekly_plan { enabled:, posts:, platforms: [] }
      def update
        ::Agents::WeeklyPlan.update!(membership, settings_params)
        render_plan
      rescue ArgumentError => e
        render_error(e.message, code: "invalid_settings")
      end

      # POST /v1/workspaces/:workspace_id/weekly_plan/start — plans this week
      # now, when it has no plan yet.
      def start
        problem = start_problem
        return render_error(problem, code: "plan_unavailable") if problem

        ::Agents::Planner.queue(workspace: current_workspace, user: current_user, week_of: week, trigger: "user")
        render_plan(status: :accepted)
      end

      private

      def authorize_member
        authorize AgentRun.new(workspace: current_workspace, user: current_user), :create?
      end

      def membership
        @membership ||= current_workspace.workspace_memberships.active_members.find_by!(user_id: current_user.id)
      end

      def week = @week ||= ::Agents::WeeklyPlan.week_of(current_workspace)

      def start_problem
        return "Turn on your weekly plan first." unless ::Agents::WeeklyPlan.settings(membership)["enabled"]
        return "This week already has a plan." if ::Agents::WeeklyPlan.planned?(current_workspace, current_user, week)

        ::Agents::Control.reason(::Agents::Planner.agent_name, current_workspace)
      end

      def render_plan(status: :ok)
        latest = ::Agents::WeeklyPlan.plan_run(current_workspace, current_user)
        render json: { data: {
          settings: ::Agents::WeeklyPlan.settings(membership),
          available_platforms: ::Agents::WeeklyPlan.available_platforms(membership),
          week_of: week.iso8601,
          next_plan_at: next_plan_at.iso8601,
          can_start: start_problem.nil?,
          plan: ::Agents::WeeklyPlanStatus.as_json(latest)
        } }, status: status
      end

      # The next Monday morning a plan is made, where the workspace is.
      def next_plan_at
        tz = current_workspace.tz
        now = Time.current.in_time_zone(tz)
        monday = now.to_date.beginning_of_week(:monday)
        monday += 7 if now.to_date > monday || now.hour >= ::Agents::WeeklyPlan::PLAN_HOUR
        tz.local(monday.year, monday.month, monday.day, ::Agents::WeeklyPlan::PLAN_HOUR)
      end

      def settings_params
        params.slice(:enabled, :posts, :platforms).permit(:enabled, :posts, platforms: []).to_h
      end
    end
  end
end
