class TeamSerializer
include JSONAPI::Serializer

attributes :name, :description, :metadata, :created_at, :updated_at

attribute :member_count do |team|
  team.members.count
end
end

