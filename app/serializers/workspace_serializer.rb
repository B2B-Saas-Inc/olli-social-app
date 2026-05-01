class WorkspaceSerializer
  include JSONAPI::Serializer

  attributes :name, :slug, :description, :domain,
             :domain_verified, :health_score, :settings,
             :industry, :company_size,
             :created_at, :updated_at

  attribute :logo_url do |workspace|
    if workspace.logo_attachment.attached?
      url_options = Rails.application.config.action_controller.default_url_options || {}
      host = url_options[:host] || "localhost"
      port = url_options[:port] || 3000
      Rails.application.routes.url_helpers.rails_blob_url(workspace.logo_attachment, host: host, port: port)
    end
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
