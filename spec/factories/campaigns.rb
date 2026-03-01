# frozen_string_literal: true

FactoryBot.define do
  factory :campaign do
    association :workspace
    sequence(:title) { |n| "Campaign #{n}" }
    status { :draft }
    purpose { :awareness }
    created_by_id { create(:user).id }
  end
end
