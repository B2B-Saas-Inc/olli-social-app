# frozen_string_literal: true

FactoryBot.define do
  factory :usage_quota do
    association :workspace
    association :subscription_plan
    limits { { "members" => 5, "integrations" => 3, "drafts" => 100, "ai_generations" => 50 } }
  end
end
