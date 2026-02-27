module Api
module V1
module Admin
class WorkspacesController < BaseController
before_action :require_superadmin!
before_action :set_workspace, only: [:show, :update, :destroy, :suspend, :unsuspend]
skip_before_action :set_current_workspace

    # GET /api/v1/admin/workspaces  
    def index  
      workspaces = Workspace.includes(:owner, :workspace_subscription)

      workspaces = workspaces.search_by_name(params[:q]) if params[:q].present?  
      workspaces = workspaces.suspended if params[:suspended] == "true"  
      workspaces = workspaces.active if params[:active] == "true"

      workspaces = workspaces.order(created_at: :desc)

      render_paginated(workspaces, WorkspaceSerializer)  
    end

    # GET /api/v1/admin/workspaces/:id  
    def show  
      render_resource(@workspace, WorkspaceSerializer, include: [:owner])  
    end

    # PATCH /api/v1/admin/workspaces/:id  
    def update  
      if @workspace.update(admin_workspace_params)  
        render_resource(@workspace, WorkspaceSerializer)  
      else  
        render json: {  
          error: {  
            code: "unprocessable_entity",  
            message: "Update failed.",  
            details: @workspace.errors.full_messages  
          }  
        }, status: :unprocessable_entity  
      end  
    end

    # DELETE /api/v1/admin/workspaces/:id  
    def destroy  
      @workspace.destroy!  
      render json: { message: "Workspace deleted by admin." }, status: :ok  
    end

    # POST /api/v1/admin/workspaces/:id/suspend  
    def suspend  
      @workspace.update!(  
        suspended_at: Time.current,  
        suspended_by: current_user.id,  
        suspension_reason: params[:reason]  
      )  
      render json: { message: "Workspace suspended.", data: WorkspaceSerializer.new(@workspace).serializable_hash[:data] }  
    end

    # POST /api/v1/admin/workspaces/:id/unsuspend  
    def unsuspend  
      @workspace.update!(  
        suspended_at: nil,  
        suspended_by: nil,  
        suspension_reason: nil  
      )  
      render json: { message: "Workspace unsuspended.", data: WorkspaceSerializer.new(@workspace).serializable_hash[:data] }  
    end

    private

    def set_workspace  
      @workspace = Workspace.find(params[:id])  
    end

    def admin_workspace_params  
      params.require(:workspace).permit(:name, :description, :health_score,  
                                        :domain, :domain_verified, settings: {})  
    end  
  end  
end  
end
end

