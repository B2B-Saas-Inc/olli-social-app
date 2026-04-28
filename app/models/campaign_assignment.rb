# frozen_string_literal: true

class CampaignAssignment < ApplicationRecord
belongs_to :campaign
belongs_to :user

# Validations
validates :user_id, uniqueness: { scope: :campaign_id, message: "is already assigned to this campaign" }

# Delegate
delegate :workspace, to: :campaign
end

