class WorkspaceMembershipSerializer
include JSONAPI::Serializer

attributes :role, :status, :joined_at, :created_at

belongs_to :user, serializer: UserSerializer
belongs_to :workspace, serializer: WorkspaceSerializer
end

