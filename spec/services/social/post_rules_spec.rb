# frozen_string_literal: true

require "rails_helper"

RSpec.describe Social::PostRules do
  it "counts links as 23 and CJK as two on X" do
    expect(described_class.length_for("twitter", "hi https://example.com/#{"a" * 60}")).to eq(26)
    expect(described_class.length_for("twitter", "日本")).to eq(4)
    expect(described_class.length_for("twitter", "👍")).to eq(2)
  end

  it "requires an image for Instagram and text elsewhere" do
    expect(described_class.errors("instagram", "caption", nil)).to include("Instagram posts need a JPEG image or a video.")
    expect(described_class.errors("linkedin", " ", nil)).to include("LinkedIn posts need some text.")
    expect(described_class.errors("twitter", "a" * 281, nil).first).to include("280")
  end
end
