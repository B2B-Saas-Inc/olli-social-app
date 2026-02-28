class CampaignSerializer
  include JSONAPI::Serializer

  attributes :title, :description, :purpose, :status,
             :campaign_length_type, :campaign_duration_days,
             :messaging_snippets, :platforms, :tags,
             :start_date, :end_date, :created_at, :updated_at

  attribute :assigned_user_count do |campaign|
    campaign.campaign_assignments.count
  end

  belongs_to :creator, serializer: UserSerializer, record_type: :user
  has_many :teams,          serializer: TeamSerializer
  has_many :products,       serializer: ProductSerializer
  has_many :assigned_users, serializer: UserSerializer, record_type: :user
  has_many :icps,           serializer: ::IcpSerializer
  has_many :industries,     serializer: ::IndustrySerializer
end
