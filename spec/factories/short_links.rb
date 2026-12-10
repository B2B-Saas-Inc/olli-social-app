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

  factory :bio_page do
    workspace
    sequence(:handle) { |n| "brand#{n}" }
    display_name { "Brand" }
    status { "published" }
    published_at { 10.days.ago }
  end

  factory :bio_item do
    bio_page
    workspace { bio_page.workspace }
    kind { "link" }
    sequence(:title) { |n| "Link #{n}" }
    sequence(:url) { |n| "https://example.com/page#{n}" }
    sequence(:position) { |n| n }
  end

  factory :bio_signup do
    bio_page
    workspace { bio_page.workspace }
    name { "Sam Visitor" }
    sequence(:email) { |n| "visitor#{n}@example.com" }
  end
end
