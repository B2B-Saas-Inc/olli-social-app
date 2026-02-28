# frozen_string_literal: true

FactoryBot.define do
  factory :draft do
    association :workspace
    association :user
    content { "Test draft content" }
    platform { "linkedin" }
  end
end
