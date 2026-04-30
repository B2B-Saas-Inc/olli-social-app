# frozen_string_literal: true

FactoryBot.define do
  factory :ai_conversation do
    association :workspace
    association :user
    title { "New conversation" }
    status { "active" }
    metadata { {} }
  end
end
