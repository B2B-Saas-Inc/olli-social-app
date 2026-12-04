class WorkspaceSerializer
  include JSONAPI::Serializer

  attributes :name, :slug, :description, :domain,
             :domain_verified, :health_score, :settings,
             :industry, :company_size,
             :created_at, :updated_at

  attribute :logo_url do |workspace|
    if workspace.logo_attachment.attached?
      # The mailer options hold the API's public host; the controller ones are not set anywhere.
      Rails.application.routes.url_helpers.rails_blob_url(
        workspace.logo_attachment, **Rails.application.config.action_mailer.default_url_options
      )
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
