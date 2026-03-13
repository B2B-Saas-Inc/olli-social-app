class WorkspaceSerializer
include JSONAPI::Serializer

attributes :name, :slug, :logo_url, :description, :domain,
:domain_verified, :health_score, :settings,
:industry, :company_size,
:created_at, :updated_at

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

