# frozen_string_literal: true

require "rails_helper"

RSpec.describe Campaign, type: :model do
  describe ".extract_variables" do
    it "returns unique variable names from a string with {{ }} tokens" do
      expect(Campaign.extract_variables("Hey {{firstName}}, from {{company}}"))
        .to eq(["firstName", "company"])
    end

    it "handles whitespace inside braces" do
      expect(Campaign.extract_variables("Hello {{ name }}")).to eq(["name"])
    end

    it "deduplicates repeated variables" do
      expect(Campaign.extract_variables("{{x}} and {{x}}")).to eq(["x"])
    end

    it "returns empty array when no variables present" do
      expect(Campaign.extract_variables("No variables here")).to eq([])
    end

    it "returns empty array for nil input" do
      expect(Campaign.extract_variables(nil)).to eq([])
    end

    it "returns empty array for empty string input" do
      expect(Campaign.extract_variables("")).to eq([])
    end
  end
end
