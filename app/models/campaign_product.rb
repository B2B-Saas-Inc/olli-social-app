class CampaignProduct < ApplicationRecord
  include CampaignLinkInWorkspace

  links_campaign_with :product
end
