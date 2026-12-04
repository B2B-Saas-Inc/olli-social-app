class CampaignTeam < ApplicationRecord
  include CampaignLinkInWorkspace

  links_campaign_with :team
end
