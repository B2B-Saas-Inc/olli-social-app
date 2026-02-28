# frozen_string_literal: true

FactoryBot.define do
  factory :api_key do
    association :user
    name { "Test Key" }
    token_prefix { "olli_sk_testpre" }
    token_digest { BCrypt::Password.create("olli_sk_testprefix_placeholder") }
    last_used_at { nil }
  end
end
