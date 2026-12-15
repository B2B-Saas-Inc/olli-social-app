# frozen_string_literal: true

# Approving a draft a held automation wrote (spec 11.5): an admin schedules it
# at the run's planned slot, or the next open slot if that time has passed.
module Api
  module V1
    class DraftApprovalsController < BaseController
      # POST /v1/workspaces/:workspace_id/drafts/:id/approve
      def approve
        draft = current_workspace.drafts.find(params[:id])
        authorize draft, :approve?
        approval = ::Automations::Approval.new(draft, user: current_user)
        events = approval.approve!
        render json: { data: { draft_id: draft.id, calendar_event_ids: events.map(&:id), scheduled_for: draft.reload.scheduled_for },
                       meta: { warnings: approval.warnings } }, status: :created
      rescue ::Automations::Approval::Refused => e
        render_error(e.message, code: "not_approvable", status: :unprocessable_content)
      rescue ::Social::Composer::Invalid => e
        render_error(e.message, code: "invalid_post", details: e.details)
      end
    end
  end
end
