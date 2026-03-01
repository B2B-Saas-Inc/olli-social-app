# frozen_string_literal: true

FactoryBot.define do
  factory :campaign do
    association :workspace
    association :creator, factory: :user
    sequence(:title) { |n| "Campaign #{n}" }
    status { :draft }
    purpose { :awareness }
  end
end
