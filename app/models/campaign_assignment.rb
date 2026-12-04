class CampaignAssignment < ApplicationRecord
  belongs_to :campaign
  belongs_to :user

  # Who is assigned is part of the campaign the app shows.
  after_destroy :announce_campaign_change
  after_save :announce_campaign_change

  # Validations
  validates :user_id, uniqueness: { scope: :campaign_id, message: "is already assigned to this campaign" }
  # Checked only while the person is being assigned: someone who has since left
  # stays on the campaign until removed.
  validate :user_must_be_active_member, if: -> { will_save_change_to_user_id? || will_save_change_to_campaign_id? }

  # Delegate
  delegate :workspace, to: :campaign

  private

  # A missing user is already refused by belongs_to.
  def user_must_be_active_member
    return unless user && campaign
    return if user.member_of?(campaign.workspace)

    errors.add(:user, "is not an active member of this workspace")
  end

  def announce_campaign_change
    BroadcastService.announce_activity(workspace_id: campaign.workspace_id, event_type: "campaign_updated",
                                       id: campaign_id)
  end
end
