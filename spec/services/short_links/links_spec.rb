# frozen_string_literal: true

require "rails_helper"

RSpec.describe ShortLinks::Links do
  # src/lib/shortLinks.test.mjs reads the same cases.
  JSON.parse(Rails.root.join("spec/fixtures/short_links/links.json").read).each do |example|
    it "finds #{example["links"].inspect} in #{example["text"].inspect}" do
      expect(described_class.find(example["text"]).map(&:url)).to eq(example["links"])
    end
  end

  it "replaces the links it is given new text for and leaves the rest" do
    text = "One https://a.example.com/x, two https://b.example.com/y."
    replaced = described_class.replace(text) { |url| "SHORT" if url.include?("a.") }

    expect(replaced).to eq("One SHORT, two https://b.example.com/y.")
  end

  it "keeps offsets right after multibyte characters" do
    link = described_class.find("Café ☕ https://example.com/x").first

    expect("Café ☕ https://example.com/x"[link.start...link.finish]).to eq("https://example.com/x")
  end
end
