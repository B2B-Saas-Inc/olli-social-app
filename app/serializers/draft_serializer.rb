# frozen_string_literal: true

class DraftSerializer
include JSONAPI::Serializer

attributes :content, :platform, :scheduled_for, :created_at, :updated_at

belongs_to :user, serializer: UserSerializer
belongs_to :campaign, serializer: CampaignSerializer
end

