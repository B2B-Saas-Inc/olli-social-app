# frozen_string_literal: true

class CampaignSerializer
  include JSONAPI::Serializer

  attributes :title, :description, :purpose, :status,
             :campaign_length_type, :campaign_duration_days,
             :platforms, :tags,
             :start_date, :end_date, :created_at, :updated_at

  attribute :messaging_snippets do |campaign|
    Array(campaign.messaging_snippets).map do |snippet|
      text = snippet["text"].to_s
      { "text" => text, "variables" => Campaign.extract_variables(text) }
    end
  end

  # People on the campaign through its teams or a direct assignment.
  attribute :assigned_user_count do |campaign|
    campaign.member_ids.size
  end

  belongs_to :creator, serializer: UserSerializer, record_type: :user, id_method_name: :created_by_id
  has_many :teams,          serializer: TeamSerializer, &:workspace_teams
  has_many :products,       serializer: ProductSerializer, &:workspace_products
  has_many :assigned_users, serializer: UserSerializer, record_type: :user
  has_many :icps,           serializer: ::ICPSerializer, &:workspace_icps
  has_many :industries,     serializer: ::IndustrySerializer, &:workspace_industries
end
