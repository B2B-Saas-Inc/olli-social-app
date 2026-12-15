# frozen_string_literal: true

FactoryBot.define do
  factory :compose_prompt do
    workspace
    sequence(:title) { |n| "Prompt #{n}" }
    body { "Write a post." }
    category { "custom" }
  end
end
