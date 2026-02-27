class IntegrationSerializer
include JSONAPI::Serializer

attributes :platform, :integration_type, :status,
:scopes, :platform_settings,
:connected_at, :last_sync_at, :created_at, :updated_at

attribute :token_expired do |integration|
integration.token_expired?
end
end

