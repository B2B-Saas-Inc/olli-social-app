# frozen_string_literal: true

class CampaignMailer < ApplicationMailer
  def assignment_notification(user, campaign)
    @user = user
    @campaign = campaign
    @workspace = campaign.workspace
    @campaign_url = "#{frontend_url}/workspaces/#{@workspace.slug}/campaigns/#{@campaign.id}"

    mail(
      to: @user.email,
      subject: "You've been assigned to campaign: #{@campaign.title}"
    )
  end
end
