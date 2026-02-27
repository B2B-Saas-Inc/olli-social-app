module Api
module V1
class WorkspaceInvitationsController < BaseController
before_action :require_workspace_admin!, only: [:create, :destroy]
before_action :set_invitation, only: [:destroy, :accept]

  # GET /api/v1/workspaces/:workspace_id/invitations  
  def index  
    invitations = current_workspace.workspace_invitations  
                                   .includes(:inviter)  
                                   .pending  
                                   .order(created_at: :desc)

    render_paginated(invitations, WorkspaceInvitationSerializer)  
  end

  # POST /api/v1/workspaces/:workspace_id/invitations  
  def create  
    result = WorkspaceService.new(current_user).invite_member(  
      workspace: current_workspace,  
      email: invitation_params[:email],  
      role: invitation_params[:role]  
    )

    if result[:success]  
      render_resource(result[:invitation], WorkspaceInvitationSerializer, status: :created)  
    else  
      render_error(result[:error])  
    end  
  end

  # DELETE /api/v1/workspaces/:workspace_id/invitations/:id  
  def destroy  
    @invitation.destroy!  
    render json: { message: "Invitation revoked successfully." }, status: :ok  
  end

  # POST /api/v1/workspaces/:workspace_id/invitations/:id/accept  
  def accept  
    if @invitation.accept!(current_user)  
      render json: {  
        data: WorkspaceMembershipSerializer.new(  
          current_user.membership_for(current_workspace)  
        ).serializable_hash[:data],  
        message: "Invitation accepted successfully."  
      }, status: :ok  
    else  
      render_error("Unable to accept invitation. It may have expired.")  
    end  
  end

  private

  def set_invitation  
    @invitation = current_workspace.workspace_invitations.find(params[:id])  
  end

  def invitation_params  
    params.require(:invitation).permit(:email, :role)  
  end  
end  
end
end

