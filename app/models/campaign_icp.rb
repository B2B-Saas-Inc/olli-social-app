class CampaignICP < ApplicationRecord
  include CampaignLinkInWorkspace

  links_campaign_with :icp

  # Validations
  validates :icp_id, uniqueness: { scope: :campaign_id }
end
