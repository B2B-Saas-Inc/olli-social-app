# frozen_string_literal: true

class CampaignTeam < ApplicationRecord
  belongs_to :campaign
  belongs_to :team
end
