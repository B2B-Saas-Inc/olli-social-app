# frozen_string_literal: true

require "rails_helper"

RSpec.describe Feed::CanonicalUrl do
  it "treats two shares of one page as the same link" do
    a = described_class.call("https://www.News.example/story/?utm_source=x&b=2&a=1#top")
    b = described_class.call("https://news.example:443/story?a=1&b=2&fbclid=123")
    expect(a).to eq(b)
    expect(a).to eq("https://news.example/story?a=1&b=2")
  end

  it "keeps parameters that change the page" do
    expect(described_class.call("https://shop.example/item?id=1")).not_to eq(described_class.call("https://shop.example/item?id=2"))
  end
end
