# frozen_string_literal: true

class WorkspaceMembershipSerializer
include JSONAPI::Serializer

attributes :role, :status, :joined_at, :created_at

attribute :user do |membership|
  u = membership.user
  next nil unless u

  {
    id: u.id,
    email: u.email,
    display_name: u.display_name,
    photo_url: u.photo_url
  }
end
end

