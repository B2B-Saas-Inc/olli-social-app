# frozen_string_literal: true

FactoryBot.define do
  factory :invoice do
    association :workspace
    amount_cents { 2900 }
    status { :paid }
    stripe_invoice_id { "in_test_#{SecureRandom.hex(8)}" }
    period_start { 1.month.ago }
    period_end { Time.current }

    trait :open do
      status { :open }
    end

    trait :draft do
      status { :draft }
    end
  end
end
