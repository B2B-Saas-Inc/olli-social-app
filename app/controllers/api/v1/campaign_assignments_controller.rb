module Api
module V1
class CampaignAssignmentsController < BaseController
before_action :set_campaign

  # GET /api/v1/workspaces/:workspace_id/campaigns/:campaign_id/assignments  
  def index  
    assignments = @campaign.campaign_assignments.includes(:user)  
    render_paginated(assignments, CampaignAssignmentSerializer, include: [:user])  
  end

  # POST /api/v1/workspaces/:workspace_id/campaigns/:campaign_id/assignments  
  def create  
    authorize @campaign, :update?

    user = current_workspace.members.find(params[:user_id])  
    assignment = @campaign.campaign_assignments.build(user: user)

    if assignment.save  
      NotificationService.notify(  
        user: user,  
        workspace: current_workspace,  
        type: "campaign_assigned",  
        title: "Campaign Assignment",  
        body: "You have been assigned to campaign: #{@campaign.title}",  
        data: { campaign_id: @campaign.id }  
      )

      render_resource(assignment, CampaignAssignmentSerializer, status: :created)  
    else  
      render json: {  
        error: {  
          code: "unprocessable_entity",  
          message: "Assignment failed.",  
          details: assignment.errors.full_messages  
        }  
      }, status: :unprocessable_entity  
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

