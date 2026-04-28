# frozen_string_literal: true

class CampaignAssignmentSerializer
include JSONAPI::Serializer

attributes :created_at

belongs_to :user, serializer: UserSerializer
belongs_to :campaign, serializer: CampaignSerializer
end

