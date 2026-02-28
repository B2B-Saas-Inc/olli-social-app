# frozen_string_literal: true

FactoryBot.define do
  factory :user do
    sequence(:email) { |n| "user#{n}@example.com" }
    password { "password123!" }
    password_confirmation { "password123!" }
    display_name { "Test User" }
    confirmed_at { Time.current }

    trait :superadmin do
      superadmin { true }
    end
  end
end
