# frozen_string_literal: true

FactoryBot.define do
  factory :integration do
    association :workspace
    association :user
    platform { "linkedin" }
    status { :active }
    platform_settings { {} }
  end
end
