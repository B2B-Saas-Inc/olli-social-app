# frozen_string_literal: true

module Api
module V1
class WorkspaceMembershipsController < BaseController
before_action :set_membership, only: [:show, :update, :destroy]

  # GET /api/v1/workspaces/:workspace_id/memberships  
  def index  
    memberships = current_workspace.workspace_memberships.includes(:user)

    memberships = memberships.where(status: params[:status]) if params[:status].present?  
    memberships = memberships.where(role: params[:role]) if params[:role].present?

    render_paginated(memberships, WorkspaceMembershipSerializer)
  end

  # GET /api/v1/workspaces/:workspace_id/memberships/:id  
  def show  
    authorize @membership, policy_class: WorkspaceMembershipPolicy  
    render_resource(@membership, WorkspaceMembershipSerializer)
  end

  # PATCH /api/v1/workspaces/:workspace_id/memberships/:id  
  def update  
    authorize @membership, policy_class: WorkspaceMembershipPolicy

    if @membership.update(membership_params)  
      render_resource(@membership, WorkspaceMembershipSerializer)  
    else  
      render json: {  
        error: {  
          code: "unprocessable_entity",  
          message: "Update failed.",  
          details: @membership.errors.full_messages  
        }  
      }, status: :unprocessable_entity  
    end  
  end

  # DELETE /api/v1/workspaces/:workspace_id/memberships/:id  
  def destroy  
    authorize @membership, policy_class: WorkspaceMembershipPolicy  
    @membership.destroy!  
    render json: { message: "Member removed successfully." }, status: :ok  
  end

  # GET /api/v1/workspaces/:workspace_id/memberships/my_teams
  def my_teams
    teams = current_user.teams.where(workspace_id: current_workspace.id)
    serialized = TeamSerializer.new(teams).serializable_hash[:data] || []
    render json: { data: serialized }
  end

  private

  def set_membership
    @membership = current_workspace.workspace_memberships.find(params[:id])
  end

  def membership_params  
    params.require(:membership).permit(:role, :status)  
  end  
end  
end
end

