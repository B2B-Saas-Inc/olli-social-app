# frozen_string_literal: true

# Asking the scheduling agent for a time for one draft. The time comes back on
# the draft as schedule_suggestion a minute or so later; nothing is scheduled.
module Api
  module V1
    class DraftSuggestionsController < BaseController
      # POST /v1/workspaces/:workspace_id/drafts/:id/suggest_time
      def create
        draft = current_workspace.drafts.find(params[:id])
        authorize draft, :suggest_time?
        problem = Agents::Control.reason(Agents::Scheduler.agent_name, current_workspace)
        return render_error(problem, code: "agents_unavailable") if problem
        return render_error("Choose the draft's network first.", code: "no_network") if draft.platform.blank?

        Agents::SchedulerJob.perform_later(current_workspace.id, [draft.id], current_user.id)
        render json: { data: { queued: true } }, status: :accepted
      end
    end
  end
end
