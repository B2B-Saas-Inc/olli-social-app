# frozen_string_literal: true

FactoryBot.define do
  factory :workspace do
    sequence(:name) { |n| "Workspace #{n}" }
    association :owner, factory: :user

    after(:create) do |workspace|
      create(:workspace_membership,
             user: workspace.owner,
             workspace: workspace,
             role: :admin,
             status: :active)
    end
  end
end
