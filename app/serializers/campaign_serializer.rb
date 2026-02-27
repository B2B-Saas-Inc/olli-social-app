class CampaignSerializer
include JSONAPI::Serializer

attributes :title, :description, :purpose, :status,
:start_date, :end_date, :created_at, :updated_at

attribute :assigned_user_count do |campaign|
campaign.campaign_assignments.count
end

belongs_to :creator, serializer: UserSerializer, record_type: :user
belongs_to :team, serializer: TeamSerializer
has_many :assigned_users, serializer: UserSerializer, record_type: :user
end

