module Api
module V1
class CampaignsController < BaseController
before_action :set_campaign, only: [:show, :update, :destroy]

  # GET /api/v1/workspaces/:workspace_id/campaigns  
  def index  
    campaigns = current_workspace.campaigns.includes(:creator, :team, :assigned_users)

    campaigns = campaigns.by_status(params[:status]) if params[:status].present?  
    campaigns = campaigns.for_team(params[:team_id]) if params[:team_id].present?  
    campaigns = campaigns.assigned_to(current_user) if params[:assigned_to_me].present?

    campaigns = campaigns.order(created_at: :desc)

    render_paginated(campaigns, CampaignSerializer, include: [:creator, :assigned_users])  
  end

  # GET /api/v1/workspaces/:workspace_id/campaigns/:id  
  def show  
    authorize @campaign  
    render_resource(@campaign, CampaignSerializer, include: [:creator, :assigned_users, :team])  
  end

  # POST /api/v1/workspaces/:workspace_id/campaigns  
  def create  
    result = CampaignService.new(current_user, current_workspace).create_campaign(campaign_params)

    if result[:success]  
      render_resource(result[:campaign], CampaignSerializer, status: :created)  
    else  
      render_error(result[:error], details: result[:details])  
    end  
  end

  # PATCH /api/v1/workspaces/:workspace_id/campaigns/:id  
  def update  
    authorize @campaign

    result = CampaignService.new(current_user, current_workspace).update_campaign(  
      campaign: @campaign,  
      params: campaign_params  
    )

    if result[:success]  
      render_resource(result[:campaign], CampaignSerializer)  
    else  
      render_error(result[:error], details: result[:details])  
    end  
  end

  # DELETE /api/v1/workspaces/:workspace_id/campaigns/:id  
  def destroy  
    authorize @campaign  
    @campaign.destroy!  
    render json: { message: "Campaign deleted successfully." }, status: :ok  
  end

  private

  def set_campaign  
    @campaign = current_workspace.campaigns.find(params[:id])  
  end

  def campaign_params  
    params.require(:campaign).permit(  
      :title, :description, :purpose, :status,  
      :team_id, :start_date, :end_date,  
      assigned_user_ids: [], icp_ids: [], industry_ids: []  
    )  
  end  
end  
end
end

