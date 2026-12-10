class DraftSerializer
  include JSONAPI::Serializer

  attributes :content, :platform, :scheduled_for, :created_at, :updated_at, :variants, :media_asset_id, :media_items, :link_settings, :fit_media_sizes

  belongs_to :user, serializer: UserSerializer
  belongs_to :campaign, serializer: CampaignSerializer, &:workspace_campaign
end
