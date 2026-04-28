# frozen_string_literal: true

FactoryBot.define do
  factory :billing_event do
    association :workspace
    event_type { "subscription.synced" }
    payload { { "stripe_subscription_id" => "sub_test_123" } }

    trait :processed do
      processed_at { Time.current }
    end
  end
end
