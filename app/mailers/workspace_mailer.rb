# frozen_string_literal: true

class WorkspaceMailer < ApplicationMailer
  def invitation(invitation)
    @invitation = invitation
    @workspace = invitation.workspace
    @inviter = invitation.inviter
    @accept_url = "#{frontend_url}/invitations/#{invitation.token}/accept"

    mail(
      to: @invitation.email,
      subject: "You've been invited to join #{@workspace.name} on olli"
    )
  end
end
