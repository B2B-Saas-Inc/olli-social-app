class TeamMembershipSerializer
include JSONAPI::Serializer

attributes :created_at

belongs_to :user, serializer: UserSerializer
belongs_to :team, serializer: TeamSerializer
end

