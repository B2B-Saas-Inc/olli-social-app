class AmplificationPostSerializer
include JSONAPI::Serializer

attributes :original_post_id, :platform, :metrics, :created_at

attribute :participant_count do |post|
post.participant_count
end
end

