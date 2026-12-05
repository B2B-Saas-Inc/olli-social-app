class SubscriptionPlanSerializer
  include JSONAPI::Serializer

  attributes :name, :slug, :stripe_price_id, :stripe_product_id,
             :annual_stripe_price_id, :annual_price_cents,
             :price_per_user_cents, :features, :limits, :active,
             :created_at, :updated_at

  attribute :price_per_user_dollars do |plan|
    plan.price_per_user_dollars
  end

  attribute :free do |plan|
    plan.free?
  end
end
