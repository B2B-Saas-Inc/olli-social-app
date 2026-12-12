# frozen_string_literal: true

# The caller's own goals (spec 9.1, 12.4). Personal: another person's goal is
# not found, whoever asks, admins included.
module Api
  module V1
    module Me
      class GoalsController < BaseController
        require_module :goals

        # GET /v1/workspaces/:workspace_id/me/goals
        def index
          authorize Goal.new(workspace: current_workspace, user: current_user)
          period = ::Goals::Period.new(current_workspace)
          activity = ::Goals::Activity.new(current_workspace, current_user)
          goals = policy_scope(current_workspace.goals).active.order(:created_at)
          render json: { data: goals.map { |goal| goal_json(goal, period: period, activity: activity) } }
        end

        # POST /v1/workspaces/:workspace_id/me/goals
        def create
          goal = current_workspace.goals.build(goal_params.merge(user: current_user))
          authorize goal
          return render_error(goal.errors.full_messages.first, details: goal.errors.to_hash) unless goal.save

          track(goal)
          render json: { data: goal_json(goal) }, status: :created
        end

        # PATCH /v1/workspaces/:workspace_id/me/goals/:id
        def update
          goal = find_goal
          authorize goal
          return render_error(goal.errors.full_messages.first, details: goal.errors.to_hash) unless goal.update(goal_params)

          render json: { data: goal_json(goal) }
        end

        # DELETE /v1/workspaces/:workspace_id/me/goals/:id
        def destroy
          goal = find_goal
          authorize goal
          goal.archive!
          head :no_content
        end

        private

        def find_goal
          policy_scope(current_workspace.goals).active.find(params[:id])
        end

        def goal_params
          source = params[:goal].presence || params
          source.permit(:kind, :target, :period)
        end

        def goal_json(goal, **)
          progress = ::Goals::Progress.new(goal, **)
          progress.record_met
          { id: goal.id, type: "goal", attributes: progress.as_json.except(:id) }
        end

        def track(goal)
          ProductEvent.capture("goal_created", user: current_user, workspace: current_workspace,
                                               properties: { kind: goal.kind, period: goal.period })
        end
      end
    end
  end
end
