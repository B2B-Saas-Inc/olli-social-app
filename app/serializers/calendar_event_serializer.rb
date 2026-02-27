class CalendarEventSerializer
include JSONAPI::Serializer

attributes :title, :content, :platform, :scheduled_for,
:status, :created_at, :updated_at

belongs_to :user, serializer: UserSerializer
belongs_to :campaign, serializer: CampaignSerializer
end

