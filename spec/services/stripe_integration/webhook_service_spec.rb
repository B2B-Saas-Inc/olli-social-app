# frozen_string_literal: true

require "rails_helper"

RSpec.describe StripeIntegration::WebhookService, type: :service do
  subject { described_class.new }

  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:plan) { create(:subscription_plan, :free) }
  let!(:subscription) do
    create(:workspace_subscription,
      workspace: workspace,
      subscription_plan: plan,
      stripe_customer_id: "cus_test_webhook",
      stripe_subscription_id: "sub_test_webhook",
      status: :active)
  end

  before do
    allow(PosthogService).to receive(:group_identify)
  end

  describe "#process" do
    it "handles customer.subscription.updated events" do
      event_data = {
        "id" => "sub_test_webhook",
        "customer" => "cus_test_webhook",
        "status" => "active",
        "current_period_start" => Time.current.to_i,
        "current_period_end" => 1.month.from_now.to_i,
        "cancel_at_period_end" => false,
        "items" => { "data" => [{ "quantity" => 3 }] }
      }

      subject.process(
        event_id: "evt_update_123",
        event_type: "customer.subscription.updated",
        data: event_data
      )

      expect(subscription.reload.user_count).to eq(3)
    end

    it "handles customer.subscription.deleted events" do
      allow_any_instance_of(StripeIntegration::BillingService).to receive(:cancel_subscription).and_call_original

      event_data = {
        "id" => "sub_test_webhook",
        "customer" => "cus_test_webhook",
        "status" => "canceled",
        "current_period_start" => Time.current.to_i,
        "current_period_end" => 1.month.from_now.to_i,
        "cancel_at_period_end" => false,
        "items" => { "data" => [{ "quantity" => 1 }] }
      }

      # Stub mailer
      allow(BillingMailer).to receive_message_chain(:subscription_canceled, :deliver_later)

      subject.process(
        event_id: "evt_delete_123",
        event_type: "customer.subscription.deleted",
        data: event_data
      )

      expect(subscription.reload.status_canceled?).to be true
    end

    it "handles invoice.payment_succeeded events" do
      event_data = {
        "id" => "in_test_paid",
        "customer" => "cus_test_webhook",
        "amount_paid" => 2900,
        "status_transitions" => { "paid_at" => Time.current.to_i },
        "period_start" => 1.month.ago.to_i,
        "period_end" => Time.current.to_i,
        "hosted_invoice_url" => "https://invoice.stripe.com/test"
      }

      expect {
        subject.process(
          event_id: "evt_paid_123",
          event_type: "invoice.payment_succeeded",
          data: event_data
        )
      }.to change(Invoice, :count).by(1)

      invoice = Invoice.last
      expect(invoice.amount_cents).to eq(2900)
      expect(invoice.status_paid?).to be true
    end

    it "handles invoice.payment_failed events" do
      allow(BillingMailer).to receive_message_chain(:payment_failed, :deliver_later)
      allow_any_instance_of(NotificationService).to receive(:notify_admins)

      event_data = {
        "id" => "in_test_failed",
        "customer" => "cus_test_webhook",
        "amount_due" => 2900,
        "period_start" => 1.month.ago.to_i,
        "period_end" => Time.current.to_i,
        "hosted_invoice_url" => "https://invoice.stripe.com/test"
      }

      subject.process(
        event_id: "evt_failed_123",
        event_type: "invoice.payment_failed",
        data: event_data
      )

      expect(subscription.reload.status_past_due?).to be true
    end

    it "skips already-processed events (idempotency)" do
      create(:billing_event, workspace: workspace, stripe_event_id: "evt_duplicate_123")

      result = subject.process(
        event_id: "evt_duplicate_123",
        event_type: "customer.subscription.updated",
        data: {}
      )

      expect(result).to eq(:already_processed)
    end

    it "logs unhandled event types without error" do
      expect {
        subject.process(
          event_id: "evt_unknown_123",
          event_type: "some.unknown.event",
          data: {}
        )
      }.not_to raise_error
    end
  end
end
