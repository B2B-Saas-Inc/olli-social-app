# frozen_string_literal: true

# An optional campaign, which has to belong to the record's own workspace.
module CampaignInWorkspace
  extend ActiveSupport::Concern

  included do
    belongs_to :campaign, optional: true

    # Checked only while the campaign is being set, so that a row which already
    # points elsewhere can still be edited, published or cleaned up.
    validate :campaign_must_be_in_workspace, if: :setting_campaign?
  end

  # The campaign, unless the stored one belongs to another workspace.
  def workspace_campaign
    campaign if campaign && campaign.workspace_id == workspace_id
  end

  private

  def setting_campaign?
    campaign_id_changed? || workspace_id_changed? || unreadable_campaign_id?
  end

  # Text that is not a UUID is read as no campaign at all.
  def unreadable_campaign_id?
    campaign_id.nil? && campaign_id_before_type_cast.present?
  end

  def campaign_must_be_in_workspace
    return if campaign_id.nil? && !unreadable_campaign_id?
    return if workspace_campaign

    errors.add(:campaign, "was not found in this workspace")
  end
end
