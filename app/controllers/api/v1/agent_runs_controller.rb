# frozen_string_literal: true

module Api
  module V1
    # Agent runs a person starts. Today: a brief for the orchestrator, which
    # saves one draft per author and network. Only where ai-agents is on.
    class AgentRunsController < BaseController
      require_module "ai-agents"

      # GET /v1/workspaces/:workspace_id/agent_runs — the runs people started,
      # newest first; a member sees their own.
      def index
        authorize AgentRun.new(workspace: current_workspace), :index?
        runs = policy_scope(current_workspace.agent_runs).where(parent_run_id: nil, trigger: "user")
        runs = runs.where(user: current_user) unless policy(AgentRun.new(workspace: current_workspace)).see_all?
        render_paginated(runs.order(created_at: :desc), AgentRunSerializer)
      end

      # GET /v1/workspaces/:workspace_id/agent_runs/:id — with its writer runs.
      def show
        run = current_workspace.agent_runs.find(params[:id])
        authorize run
        render_resource(run, AgentRunSerializer, params: { steps: true })
      end

      # POST /v1/workspaces/:workspace_id/agent_runs
      #   { brief: { goal:, platforms: [], sources: [], author_ids: [], campaign_id:, angle:,
      #              image: { mode: "freeform" | "template", template_id: } } }
      def create
        authorize AgentRun.new(workspace: current_workspace, user: current_user), :create?
        brief = ::Agents::Brief.from(workspace: current_workspace, user: current_user, params: brief_params)
        return render_error("You can only have agents write as yourself.", status: :forbidden) unless
          policy(AgentRun.new(workspace: current_workspace)).write_as?(brief.authors)

        problem = ::Agents::Control.reason(::Agents::Orchestrator.agent_name, current_workspace)
        return render_error(problem, code: "agents_unavailable") if problem

        refusal = brief.image && ::Agents::PostImages.refusal(current_workspace, current_user)
        return render_error(refusal[:error], status: :forbidden, code: refusal[:code]) if refusal

        run = ::Agents::Orchestrator.queue(workspace: current_workspace, user: current_user, brief: brief)
        render_resource(run, AgentRunSerializer, status: :accepted)
      rescue ::Agents::Brief::Invalid => e
        render_error(e.message, code: "invalid_brief")
      end

      private

      def brief_params
        params.require(:brief).permit(:goal, :campaign_id, :angle, platforms: [], author_ids: [],
                                                                   sources: %i[url text], image: %i[mode template_id]).to_h
      end
    end
  end
end
