# frozen_string_literal: true

FactoryBot.define do
  factory :workspace_subscription do
    association :workspace
    association :subscription_plan
    status { :active }
    user_count { 1 }
    price_per_user_cents { 0 }
    current_period_start { Time.current.beginning_of_month }
    current_period_end { Time.current.end_of_month }
    billing_type { "stripe" }

    trait :trialing do
      status { :trialing }
      trial_ends_at { 14.days.from_now }
    end

    trait :past_due do
      status { :past_due }
    end

    trait :canceled do
      status { :canceled }
    end

    trait :with_stripe do
      stripe_customer_id { "cus_test_#{SecureRandom.hex(8)}" }
      stripe_subscription_id { "sub_test_#{SecureRandom.hex(8)}" }
    end

    trait :manual_override do
      manual_override { true }
      billing_type { "manual" }
    end
  end
end
