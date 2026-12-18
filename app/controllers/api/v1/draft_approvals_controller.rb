# frozen_string_literal: true

# Deciding on a draft that waits for approval.
#
# A held automation's draft (spec 11.5) is approved by an admin and scheduled
# at the run's planned slot, or the next open slot if that time has passed.
# A draft the agents wrote is approved by its author and scheduled on the
# author's account (Agents::Approval): at +at+ (an ISO 8601 time or
# "next_open_slot") if given, else the scheduling agent's suggested time,
# else the next open slot. +social_account_id+ picks among the author's
# accounts on the draft's network.
module Api
  module V1
    class DraftApprovalsController < BaseController
      before_action :set_draft

      # POST /v1/workspaces/:workspace_id/drafts/:id/approve
      def approve
        authorize @draft, :approve?
        approval, events = approve_draft
        render json: { data: { draft_id: @draft.id, calendar_event_ids: events.map(&:id), scheduled_for: @draft.reload.scheduled_for },
                       meta: { warnings: approval.warnings } }, status: :created
      rescue ::Automations::Approval::Refused, ::Agents::Approval::Refused => e
        render_error(e.message, code: "not_approvable", status: :unprocessable_content)
      rescue ::Social::Composer::Invalid => e
        render_error(e.message, code: "invalid_post", details: e.details)
      end

      # POST /v1/workspaces/:workspace_id/drafts/:id/reject
      # note: why, for the author (at most 1,000 characters).
      def reject
        authorize @draft, :reject?
        return render_error("The note is too long.", code: "invalid_note") if params[:note].to_s.length > Draft::APPROVAL_NOTE_LIMIT

        @draft.agent_written? ? ::Agents::Approval.new(@draft, user: current_user).reject!(note: params[:note]) : reject_automation_draft
        render_resource(@draft.reload, DraftSerializer, include: %i[user campaign])
      rescue ::Agents::Approval::Refused => e
        render_error(e.message, code: "not_rejectable", status: :unprocessable_content)
      end

      private

      def set_draft
        @draft = current_workspace.drafts.find(params[:id])
      end

      def approve_draft
        if @draft.agent_written?
          approval = ::Agents::Approval.new(@draft, user: current_user)
          [approval, approval.approve!(at: params[:at].presence, social_account_id: params[:social_account_id].presence)]
        else
          approval = ::Automations::Approval.new(@draft, user: current_user)
          [approval, approval.approve!]
        end
      end

      # The run ends as a draft left in Drafts.
      def reject_automation_draft
        raise ::Agents::Approval::Refused, "This draft is not waiting for approval." unless @draft.approval_state == "waiting"

        Draft.transaction do
          @draft.update!(approval_state: "rejected", approved_by: current_user, approval_decided_at: Time.current,
                         approval_note: params[:note].to_s.strip.presence)
          @draft.automation_run&.update!(status: "drafted")
        end
      end
    end
  end
end
