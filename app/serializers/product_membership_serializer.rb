# frozen_string_literal: true

class ProductMembershipSerializer
  include JSONAPI::Serializer

  attributes :created_at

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
