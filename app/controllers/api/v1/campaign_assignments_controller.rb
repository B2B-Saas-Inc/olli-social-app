module Api
  module V1
    class CampaignAssignmentsController < BaseController
      before_action :set_campaign

      # Skip policy_scope — assignments are scoped by campaign, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/campaigns/:campaign_id/assignments
      def index
        authorize @campaign, :show?

        assignments = @campaign.campaign_assignments.includes(:user)
        render_paginated(assignments, CampaignAssignmentSerializer, include: [:user])
      end

      # POST /api/v1/workspaces/:workspace_id/campaigns/:campaign_id/assignments
      def create
        authorize @campaign, :update?

        user = current_workspace.members.find(params[:user_id])
        assignment = @campaign.campaign_assignments.build(user: user)

        if assignment.save
          begin
            NotificationService.new(workspace: current_workspace)
                               .campaign_assigned(campaign: @campaign, user: user, assigned_by: current_user)
          rescue StandardError => e
            Rails.logger.error("[CampaignAssignments] Failed to send notification: #{e.message}")
          end

          render_resource(assignment, CampaignAssignmentSerializer, status: :created)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Assignment failed.",
              details: assignment.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/campaigns/:campaign_id/assignments/:id
      def destroy
        authorize @campaign, :update?
        assignment = @campaign.campaign_assignments.find(params[:id])
        assignment.destroy!
        render json: { message: "Assignment removed." }, status: :ok
      end

      private

      def set_campaign
        @campaign = current_workspace.campaigns.find(params[:campaign_id])
      end
    end
  end
end
