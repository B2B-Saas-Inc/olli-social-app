# frozen_string_literal: true

require "rails_helper"

RSpec.describe PlanFeatureService do
  let(:workspace) { create(:workspace) }

  def limits
    described_class.new(workspace.reload).features
                   .slice(:max_members, :max_campaigns, :max_ai_requests_per_month)
                   .values
  end

  describe "limits" do
    it "gives a workspace without a subscription the Free limits" do
      expect(limits).to eq([1, 1, 100])
    end

    it "gives the published limits when the stored plan sets none" do
      plan_for("team").update!(limits: {})
      put_on_plan(workspace, "team")

      expect(limits).to eq([3, 5, 5000])
    end

    it "reads the limits stored on the plan" do
      plan_for("team").update!(limits: { "members" => 7, "campaigns" => "9", "ai_generations" => 11 })
      put_on_plan(workspace, "team")

      expect(limits).to eq([7, 9, 11])
    end

    it "treats a stored -1 or null as unlimited" do
      plan_for("team").update!(limits: { "members" => -1, "campaigns" => nil, "ai_generations" => -1 })
      put_on_plan(workspace, "team")

      expect(limits).to eq([nil, nil, nil])
    end

    it "keeps the published limit where the stored value is not a number" do
      plan_for("team").update!(limits: { "members" => "lots" })
      put_on_plan(workspace, "team")

      expect(limits.first).to eq(3)
    end

    it "leaves the custom plan unlimited" do
      plan_for("custom").update!(limits: {})
      put_on_plan(workspace, "custom")

      expect(limits).to eq([nil, nil, nil])
    end
  end

  describe "features" do
    # The stored feature list names the billing page's bullets, not these gates.
    it "keeps the plan's gates whatever feature list is stored on it" do
      plan_for("team").update!(features: %w[basic_campaigns ai_content_generation])
      put_on_plan(workspace, "team")

      features = described_class.new(workspace).features

      expect(features.values_at(:api_access, :pixel_tracking, :avatar_chat, :linkedin_messaging))
        .to eq([true, true, true, true])
    end
  end

  describe "seats" do
    def seats(slug, **attributes)
      put_on_plan(workspace, slug, **attributes)
      limits.first
    end

    it "adds the seats Stripe bills beyond those the plan includes" do
      expect(seats("team", stripe_subscription_id: "sub_1", user_count: 6)).to eq(6)
    end

    it "keeps the included seats when Stripe bills fewer" do
      expect(seats("team", stripe_subscription_id: "sub_1", user_count: 1)).to eq(3)
    end

    it "ignores a seat count that Stripe does not bill" do
      expect(seats("team", user_count: 9)).to eq(3)
    end

    it "does not add seats to the Free plan" do
      expect(seats("free", stripe_subscription_id: "sub_1", user_count: 5)).to eq(1)
    end

    it "uses the seat count set by hand on a manual override" do
      expect(seats("team", manual_override: true, user_count: 2)).to eq(2)
    end

    it "keeps an unlimited plan unlimited when Stripe reports a quantity" do
      expect(seats("custom", stripe_subscription_id: "sub_1", user_count: 4)).to be_nil
    end
  end
end
