class DraftSerializer
  include JSONAPI::Serializer

  attributes :newsletter_account_id, :content, :platform, :scheduled_for, :created_at, :updated_at, :variants, :media_asset_id, :media_items,
             :link_settings, :fit_media_sizes, :approval_state, :automation_run_id, :agent_run_id,
             :schedule_suggestion, :approval_note, :approval_decided_at, :approved_by_id

  belongs_to :user, serializer: UserSerializer
  belongs_to :campaign, serializer: CampaignSerializer, &:workspace_campaign
end
