# frozen_string_literal: true

FactoryBot.define do
  factory :mention_profile do
    workspace
    sequence(:source_key) { |n| "linkedin:urn:li:person:p#{n}" }
    name { "Jane Smith" }
    kind { "person" }
  end
end
