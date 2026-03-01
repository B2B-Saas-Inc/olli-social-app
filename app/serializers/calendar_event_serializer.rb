class CalendarEventSerializer
  include JSONAPI::Serializer

  attributes :title, :content, :platform, :scheduled_for,
             :status, :created_at, :updated_at

  belongs_to :user, serializer: UserSerializer
  belongs_to :assigned_to, serializer: UserSerializer, id_method_name: :assigned_to_id
  belongs_to :campaign, serializer: CampaignSerializer
end

