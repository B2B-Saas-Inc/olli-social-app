# frozen_string_literal: true

class ProductMembershipSerializer
  include JSONAPI::Serializer

  attributes :created_at

  belongs_to :user, serializer: UserSerializer
  belongs_to :product, serializer: ProductSerializer
end
