# frozen_string_literal: true

FactoryBot.define do
  factory :short_link_domain do
    workspace
    sequence(:hostname) { |n| "go#{n}.brand.com" }
    status { :pending_dns }
  end

  factory :short_link do
    workspace
    host { "olli.link" }
    sequence(:code) { |n| "c#{n.to_s.rjust(6, "0")}" }
    destination_url { "https://example.com/pricing" }
    target_url { "https://example.com/pricing?utm_source=linkedin" }
    network { "linkedin" }
  end
end
