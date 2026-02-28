# frozen_string_literal: true

FactoryBot.define do
  factory :calendar_event do
    association :workspace
    association :user
    title { "Test Event" }
    scheduled_for { 1.day.from_now }
    platform { "linkedin" }
    status { :scheduled }
  end
end
