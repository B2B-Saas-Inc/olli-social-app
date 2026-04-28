# frozen_string_literal: true

class ProductSerializer
  include JSONAPI::Serializer

  attributes :name, :description, :metadata, :created_at, :updated_at

  attribute :member_count do |product|
    product.members.size
  end

  attribute :members do |product|
    product.members.map do |u|
      {
        id: u.id,
        email: u.email,
        display_name: u.display_name,
        photo_url: u.photo_url
      }
    end
  end
end

