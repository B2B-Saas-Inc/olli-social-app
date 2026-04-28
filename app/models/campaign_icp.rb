# frozen_string_literal: true

class CampaignICP < ApplicationRecord
belongs_to :campaign
belongs_to :icp

# Validations
validates :icp_id, uniqueness: { scope: :campaign_id }
end

