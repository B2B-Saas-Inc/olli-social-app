# frozen_string_literal: true

require "rails_helper"

RSpec.describe WorkspaceSubscription, type: :model do
  describe "validations" do
    subject { build(:workspace_subscription) }

    it { is_expected.to validate_uniqueness_of(:workspace_id) }
    it { is_expected.to validate_presence_of(:status) }
    it { is_expected.to validate_numericality_of(:user_count).is_greater_than_or_equal_to(0) }
    it { is_expected.to validate_numericality_of(:price_per_user_cents).is_greater_than_or_equal_to(0) }
  end

  describe "associations" do
    it { is_expected.to belong_to(:workspace) }
    it { is_expected.to belong_to(:subscription_plan) }
  end

  describe "enums" do
    it "supports subscription statuses" do
      expect(WorkspaceSubscription.statuses).to include(
        "active" => 0, "past_due" => 1, "canceled" => 2, "trialing" => 3, "incomplete" => 4
      )
    end
  end

  describe "#monthly_revenue_cents" do
    it "calculates revenue from user count and price" do
      subscription = build(:workspace_subscription, user_count: 5, price_per_user_cents: 2900)
      expect(subscription.monthly_revenue_cents).to eq(14_500)
    end
  end
end
