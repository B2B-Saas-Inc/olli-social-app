# frozen_string_literal: true

FactoryBot.define do
  factory :recurrence_series do
    association :workspace
    frequency   { "weekly" }
    interval    { 1 }
    end_type    { "after_occurrences" }
    occurrences { 4 }
    ends_on     { nil }

    trait :by_date do
      end_type    { "by_date" }
      occurrences { nil }
      ends_on     { 1.month.from_now.to_date }
    end
  end
end
