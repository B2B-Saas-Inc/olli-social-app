# frozen_string_literal: true

require "rails_helper"

RSpec.describe StripeIntegration::BillingService, type: :service do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:plan) { create(:subscription_plan, :free) }
  let!(:subscription) do
    create(:workspace_subscription, workspace: workspace, subscription_plan: plan, status: :active)
  end

  subject { described_class.new(workspace) }

  describe "#ensure_customer" do
    context "when workspace already has a Stripe customer" do
      it "returns the existing customer ID" do
        subscription.update!(stripe_customer_id: "cus_existing_123")

        result = subject.ensure_customer
        expect(result).to eq("cus_existing_123")
      end
    end

    context "when workspace needs a new customer" do
      it "creates a Stripe customer and stores the ID" do
        mock_customer = double("Stripe::Customer", id: "cus_new_456")
        allow(Stripe::Customer).to receive(:create).and_return(mock_customer)

        result = subject.ensure_customer
        expect(result).to eq("cus_new_456")
        expect(subscription.reload.stripe_customer_id).to eq("cus_new_456")
      end
    end
  end

  describe "#create_checkout_session" do
    before do
      subscription.update!(stripe_customer_id: "cus_test_123")
    end

    it "creates a Stripe checkout session with correct parameters" do
      mock_session = double("Stripe::Checkout::Session", url: "https://checkout.stripe.com/test")

      expect(Stripe::Checkout::Session).to receive(:create).with(
        hash_including(
          customer: "cus_test_123",
          mode: "subscription",
          payment_method_types: ["card"]
        )
      ).and_return(mock_session)

      result = subject.create_checkout_session(
        price_id: "price_team_test",
        success_url: "https://app.test/billing?status=success",
        cancel_url: "https://app.test/billing"
      )

      expect(result.url).to eq("https://checkout.stripe.com/test")
    end

    it "raises BillingError on Stripe failure" do
      allow(Stripe::Checkout::Session).to receive(:create).and_raise(
        Stripe::InvalidRequestError.new("Invalid price", "price_id")
      )

      # ensure_customer will be called first
      subscription.update!(stripe_customer_id: "cus_test_123")

      expect {
        subject.create_checkout_session(
          price_id: "price_invalid",
          success_url: "https://app.test/success",
          cancel_url: "https://app.test/cancel"
        )
      }.to raise_error(StripeIntegration::BillingService::BillingError)
    end
  end

  describe "#start_trial" do
    let(:team_plan) { create(:subscription_plan, :team) }

    before do
      subscription.update!(stripe_customer_id: "cus_test_123")
    end

    it "creates a Stripe trial subscription" do
      mock_stripe_sub = double("Stripe::Subscription",
        id: "sub_trial_123",
        trial_end: 14.days.from_now.to_i,
        current_period_start: Time.current.to_i,
        current_period_end: 14.days.from_now.to_i
      )
      allow(Stripe::Subscription).to receive(:create).and_return(mock_stripe_sub)

      result = subject.start_trial(price_id: team_plan.stripe_price_id, trial_days: 14)

      expect(result.status_trialing?).to be true
      expect(result.trial_ends_at).to be_present
    end

    it "raises error when workspace already has a subscription" do
      subscription.update!(stripe_subscription_id: "sub_existing_123")

      expect {
        subject.start_trial(price_id: "price_team_test_123")
      }.to raise_error(StripeIntegration::BillingService::BillingError, /already has an active subscription/)
    end
  end

  describe "#sync_subscription" do
    before do
      subscription.update!(stripe_subscription_id: "sub_test_sync")
    end

    it "updates subscription from Stripe webhook data" do
      stripe_data = {
        "id" => "sub_test_sync",
        "customer" => subscription.stripe_customer_id,
        "status" => "active",
        "current_period_start" => Time.current.to_i,
        "current_period_end" => 1.month.from_now.to_i,
        "cancel_at_period_end" => false,
        "items" => {
          "data" => [{ "quantity" => 5 }]
        }
      }

      result = subject.sync_subscription(stripe_data)
      expect(result).to be_present
      expect(result.user_count).to eq(5)
    end

    it "skips sync for manual override subscriptions" do
      subscription.update!(manual_override: true)

      stripe_data = {
        "id" => "sub_test_sync",
        "customer" => subscription.stripe_customer_id,
        "status" => "canceled"
      }

      result = subject.sync_subscription(stripe_data)
      expect(result).to be_nil
      expect(subscription.reload.status_active?).to be true
    end
  end
end
