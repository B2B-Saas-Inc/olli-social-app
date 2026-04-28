# frozen_string_literal: true

FactoryBot.define do
  factory :oauth_token do
    association :user
    provider { "google_oauth2" }
    sequence(:uid) { |n| "oauth_uid_#{n}" }
    access_token { "test_access_token_#{SecureRandom.hex(16)}" }
    refresh_token { "test_refresh_token_#{SecureRandom.hex(16)}" }
    expires_at { 1.hour.from_now }

    trait :expired do
      expires_at { 1.hour.ago }
    end

    trait :linkedin do
      provider { "linkedin" }
    end
  end
end
