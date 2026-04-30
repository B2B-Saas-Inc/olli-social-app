# frozen_string_literal: true

FactoryBot.define do
  factory :ai_message do
    association :ai_conversation
    role { "user" }
    content { "Hello" }

    trait :assistant do
      role { "assistant" }
      content { "Hi there" }
    end

    trait :tool do
      role { "tool" }
      content { nil }
      tool_name { "list_campaigns" }
      tool_input { { "limit" => 5 } }
      tool_result { { "success" => true, "value" => [] } }
    end
  end
end
