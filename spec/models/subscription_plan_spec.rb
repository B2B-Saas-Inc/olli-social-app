# frozen_string_literal: true

require "rails_helper"

RSpec.describe SubscriptionPlan, type: :model do
  describe "validations" do
    subject { build(:subscription_plan) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_presence_of(:slug) }
    it { is_expected.to validate_uniqueness_of(:slug).case_insensitive }
    it { is_expected.to validate_numericality_of(:price_per_user_cents).is_greater_than_or_equal_to(0) }
  end

  describe "#free?" do
    it "returns true when price is zero" do
      plan = build(:subscription_plan, price_per_user_cents: 0)
      expect(plan.free?).to be true
    end

    it "returns false when price is positive" do
      plan = build(:subscription_plan, price_per_user_cents: 2900)
      expect(plan.free?).to be false
    end
  end

  describe "#price_per_user_dollars" do
    it "converts cents to dollars" do
      plan = build(:subscription_plan, price_per_user_cents: 2900)
      expect(plan.price_per_user_dollars).to eq(29.0)
    end
  end

  describe "#limit_for" do
    it "returns the limit for a given feature" do
      plan = build(:subscription_plan, limits: { "members" => 10, "drafts" => 100 })
      expect(plan.limit_for("members")).to eq(10)
    end

    it "returns 0 for unknown features" do
      plan = build(:subscription_plan, limits: { "members" => 10 })
      expect(plan.limit_for("nonexistent")).to eq(0)
    end
  end
end
