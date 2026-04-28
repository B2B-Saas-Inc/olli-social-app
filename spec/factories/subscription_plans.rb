# frozen_string_literal: true

FactoryBot.define do
  factory :subscription_plan do
    sequence(:name) { |n| "Plan #{n}" }
    sequence(:slug) { |n| "plan-#{n}" }
    price_per_user_cents { 0 }
    active { true }
    features { ["drafts", "integrations", "ai_content_generation"] }
    limits { { "members" => 5, "integrations" => 3, "drafts" => 100, "ai_generations" => 50 } }
    archived_at { nil }

    trait :free do
      name { "Free" }
      slug { "free" }
      price_per_user_cents { 0 }
      features { ["drafts", "integrations"] }
      limits { { "members" => 3, "integrations" => 1, "drafts" => 25, "ai_generations" => 10 } }
    end

    trait :team do
      name { "Team" }
      slug { "team" }
      price_per_user_cents { 2900 }
      stripe_price_id { "price_team_test_123" }
      features { ["drafts", "integrations", "ai_content_generation", "pixel_tracking", "api_access"] }
      limits { { "members" => 25, "integrations" => 10, "drafts" => -1, "ai_generations" => 500 } }
    end

    trait :archived do
      archived_at { 1.week.ago }
    end
  end
end
