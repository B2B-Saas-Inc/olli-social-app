class CampaignIndustry < ApplicationRecord
  include CampaignLinkInWorkspace

  links_campaign_with :industry

  # Validations
  validates :industry_id, uniqueness: { scope: :campaign_id }
end
