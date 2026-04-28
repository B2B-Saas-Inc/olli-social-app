# frozen_string_literal: true

FactoryBot.define do
  factory :extension_token do
    association :user
    association :workspace
    token { SecureRandom.uuid }
    expires_at { 1.year.from_now }
    metadata { {} }

    trait :expired do
      expires_at { 1.day.ago }
    end

    trait :with_last_used do
      last_used_at { 1.hour.ago }
    end
  end
end
