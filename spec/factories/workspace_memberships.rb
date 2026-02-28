# frozen_string_literal: true

FactoryBot.define do
  factory :workspace_membership do
    association :user
    association :workspace, strategy: :build
    role { :member }
    status { :active }

    trait :admin do
      role { :admin }
    end

    trait :member do
      role { :member }
    end

    trait :influencer do
      role { :influencer }
    end

    trait :vip do
      role { :vip }
    end

    trait :inactive do
      status { :inactive }
    end

    trait :pending do
      status { :pending }
    end
  end
end
