class CampaignAssignment < ApplicationRecord
  belongs_to :campaign
  belongs_to :user

  # Who is assigned is part of the campaign the app shows.
  after_destroy :announce_campaign_change
  after_save :announce_campaign_change

  # Validations
  validates :user_id, uniqueness: { scope: :campaign_id, message: "is already assigned to this campaign" }

  # Delegate
  delegate :workspace, to: :campaign

  private

  def announce_campaign_change
    BroadcastService.announce_activity(workspace_id: campaign.workspace_id, event_type: "campaign_updated",
                                       id: campaign_id)
  end
end
