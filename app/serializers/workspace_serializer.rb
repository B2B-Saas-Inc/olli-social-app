class WorkspaceSerializer
  include JSONAPI::Serializer

  attributes :name, :slug, :description, :domain,
             :domain_verified, :health_score, :settings,
             :industry, :company_size, :time_zone,
             :created_at, :updated_at

  attribute :logo_url do |workspace|
    PublicBlobUrl.for(workspace.logo_attachment)
  end

  attribute :suspended do |workspace|
    workspace.suspended?
  end

  attribute :active_member_count do |workspace|
    workspace.active_member_count
  end

  attribute :current_plan_name do |workspace|
    workspace.current_plan&.name
  end

  belongs_to :owner, serializer: UserSerializer
end
