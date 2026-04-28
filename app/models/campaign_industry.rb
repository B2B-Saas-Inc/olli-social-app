# frozen_string_literal: true

class CampaignIndustry < ApplicationRecord
belongs_to :campaign
belongs_to :industry

# Validations
validates :industry_id, uniqueness: { scope: :campaign_id }
end

