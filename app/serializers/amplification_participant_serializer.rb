# frozen_string_literal: true

class AmplificationParticipantSerializer
  include JSONAPI::Serializer

  attributes :created_at

  attribute :user do |object|
    user = object.user
    {
      id: user.id,
      display_name: user.display_name || user.full_name,
      photo_url: user.photo_url,
      participated_at: object.created_at
    }
  end
end
