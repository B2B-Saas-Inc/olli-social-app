# frozen_string_literal: true

FactoryBot.define do
  factory :social_account do
    transient do
      platform_name { "linkedin" }
    end

    platform { platform_name }
    account_type { "personal" }
    sequence(:external_id) { |n| "acct-#{n}" }
    sequence(:name) { |n| "Account #{n}" }
    status { :active }
    workspace
    user
    integration do
      association :integration, workspace: workspace, user: user, platform: platform,
                                access_token: "token-#{platform}", platform_settings: {}
    end
  end
end
