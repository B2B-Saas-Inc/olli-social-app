# frozen_string_literal: true

FactoryBot.define do
  factory :onboarding_state do
    association :user
    association :workspace
    steps { OnboardingState::DEFAULT_STEPS.dup }
    completed_at { nil }
  end
end
