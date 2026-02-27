class TeamSerializer
include JSONAPI::Serializer

attributes :name, :created_at, :updated_at

attribute :member_count do |team|
team.members.count
end

has_many :members, serializer: UserSerializer
end

