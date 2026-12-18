# frozen_string_literal: true

require "rails_helper"

# What a Stripe subscription status does to a workspace's access, from a signed
# webhook through to the enforcement check.
RSpec.describe "Stripe subscription status", type: :request do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:headers) { auth_headers_for(user) }

  def plan(slug, price_cents)
    SubscriptionPlan.find_or_create_by!(slug: slug) do |p|
      p.name = slug.titleize
      p.price_per_user_cents = price_cents
      p.stripe_price_id = "price_#{slug}"
      p.active = true
      p.features = []
      p.limits = {}
    end
  end

  def subscribe(slug: "team", **attributes)
    WorkspaceSubscription.create!({ workspace: workspace, subscription_plan: plan(slug, slug == "free" ? 0 : 2900),
                                    status: :active, user_count: 1, price_per_user_cents: 0,
                                    stripe_customer_id: "cus_test" }.merge(attributes))
  end

  def deliver(status, subscription_id:, type: "customer.subscription.updated", **fields)
    object = {
      id: subscription_id, object: "subscription", customer: "cus_test", status: status,
      items: { object: "list", data: [{ id: "si_test", quantity: 3, price: { id: plan("team", 2900).stripe_price_id } }] }
    }.merge(fields)
    deliver_event(type, **object)
  end

  def deliver_event(type, **object)
    payload = { id: "evt_#{SecureRandom.hex(8)}", object: "event", type: type, data: { object: object } }.to_json
    timestamp = Time.current
    signature = Stripe::Webhook::Signature.compute_signature(timestamp, payload, ENV.fetch("STRIPE_WEBHOOK_SECRET"))

    perform_enqueued_jobs(only: StripeWebhookJob) do
      post "/v1/webhooks/stripe", params: payload, headers: {
        "Content-Type" => "application/json",
        "Stripe-Signature" => Stripe::Webhook::Signature.generate_header(timestamp, signature)
      }
    end
    expect(response).to have_http_status(:ok)
  end

  # An invoice names its subscription in `subscription` before API version
  # 2025-03-31.basil, and under `parent` from then on.
  def invoice_for(subscription_id, shape)
    return { subscription: subscription_id } if shape == "subscription"

    { parent: { type: "subscription_details", subscription_details: { subscription: subscription_id } } }
  end

  def fail_payment(**fields)
    deliver_event("invoice.payment_failed", id: "in_test", object: "invoice", customer: "cus_test",
                                            amount_due: 2900, **fields)
  end

  def visit_campaigns
    get "/v1/workspaces/#{workspace.id}/campaigns", headers: headers
    response
  end

  describe "on the subscription the workspace is linked to" do
    let!(:subscription) { subscribe(stripe_subscription_id: "sub_linked") }

    {
      "unpaid" => "unpaid",
      "paused" => "incomplete",
      "a_status_added_later" => "incomplete",
      "canceled" => "canceled",
      "incomplete" => "incomplete",
      "incomplete_expired" => "incomplete"
    }.each do |stripe_status, stored|
      it "stores #{stripe_status} as #{stored} and refuses access" do
        deliver(stripe_status, subscription_id: "sub_linked")

        expect(subscription.reload.status).to eq(stored)
        expect(visit_campaigns).to have_http_status(:payment_required)
      end
    end

    it "keeps access while Stripe retries a past_due payment, and ends it at unpaid" do
      deliver("past_due", subscription_id: "sub_linked")

      expect(subscription.reload.status).to eq("past_due")
      expect(visit_campaigns).to have_http_status(:ok)

      deliver("unpaid", subscription_id: "sub_linked")

      expect(subscription.reload.status).to eq("unpaid")
      expect(visit_campaigns).to have_http_status(:payment_required)
    end

    ["subscription", "parent.subscription_details"].each do |shape|
      it "marks it past_due, with access, when its invoice fails (#{shape})" do
        fail_payment(**invoice_for("sub_linked", shape))

        expect(subscription.reload.status).to eq("past_due")
        expect(visit_campaigns).to have_http_status(:ok)
      end

      it "leaves it alone when another subscription's invoice fails (#{shape})" do
        fail_payment(**invoice_for("sub_other", shape))

        expect(subscription.reload.status).to eq("active")
      end

      # Seats bought with a member import are charged with pending_if_incomplete:
      # Stripe keeps the subscription active and drops the change.
      it "leaves it alone when the invoice for a mid-period change fails (#{shape})" do
        fail_payment(billing_reason: "subscription_update", **invoice_for("sub_linked", shape))

        expect(subscription.reload.status).to eq("active")
      end
    end

    {
      "no subscription field" => {},
      "a null subscription" => { subscription: nil },
      "a null parent" => { parent: nil },
      "a quote for a parent" => { parent: { type: "quote_details", quote_details: { quote: "qt_test" },
                                            subscription_details: nil } }
    }.each do |name, fields|
      it "leaves it alone when a failed invoice has #{name}" do
        fail_payment(billing_reason: "manual", **fields)

        expect(subscription.reload.status).to eq("active")
      end
    end

    it "records the invoice and tells the owner and admins even when the status is left alone" do
      ActionMailer::Base.deliveries.clear

      fail_payment(subscription: "sub_other")
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob)

      expect(subscription.reload.status).to eq("active")
      expect(workspace.invoices.sole).to have_attributes(stripe_invoice_id: "in_test", status: "open")
      expect(workspace.billing_events.pluck(:event_type)).to eq(["invoice.payment_failed"])
      expect(ActionMailer::Base.deliveries.map(&:subject)).to include("Payment failed for #{workspace.name}")
      expect(workspace.notifications.where(notification_type: "billing_alert").map(&:user)).to eq([user])
    end

    %w[unpaid paused].each do |stripe_status|
      it "restores access when a #{stripe_status} subscription becomes active again" do
        deliver(stripe_status, subscription_id: "sub_linked")
        deliver("active", subscription_id: "sub_linked")

        expect(subscription.reload.status).to eq("active")
        expect(visit_campaigns).to have_http_status(:ok)
      end
    end

    it "follows the pause and resume events" do
      deliver("paused", subscription_id: "sub_linked", type: "customer.subscription.paused")

      expect(visit_campaigns).to have_http_status(:payment_required)

      deliver("active", subscription_id: "sub_linked", type: "customer.subscription.resumed")

      expect(visit_campaigns).to have_http_status(:ok)
    end

    it "reports a status it does not know" do
      allow(Rails.error).to receive(:report).and_call_original

      deliver("a_status_added_later", subscription_id: "sub_linked")

      expect(Rails.error).to have_received(:report).with(
        an_object_having_attributes(message: /a_status_added_later/), hash_including(handled: true)
      )
    end
  end

  describe "on another subscription of a customer whose workspace has working access" do
    let!(:subscription) { subscribe(slug: "free", current_period_end: 1.month.from_now) }
    let(:untouched) do
      { "status" => "active", "stripe_subscription_id" => nil,
        "subscription_plan_id" => plan("free", 0).id, "user_count" => 1 }
    end

    def snapshot
      subscription.reload.attributes.slice("status", "stripe_subscription_id", "subscription_plan_id", "user_count")
    end

    %w[incomplete incomplete_expired past_due unpaid paused canceled a_status_added_later].each do |stripe_status|
      it "leaves a free subscription alone when the other one is #{stripe_status}" do
        deliver(stripe_status, subscription_id: "sub_new", type: "customer.subscription.created")

        expect(snapshot).to eq(untouched)
        expect(visit_campaigns).to have_http_status(:ok)
      end
    end

    it "leaves a free subscription alone, and sends no email, when the other one is deleted" do
      ActionMailer::Base.deliveries.clear

      deliver("canceled", subscription_id: "sub_new", type: "customer.subscription.deleted")
      # Not around the delivery: its job filter would replace this one.
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob)

      expect(snapshot).to eq(untouched)
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    ["subscription", "parent.subscription_details"].each do |shape|
      it "leaves a free subscription alone when the other one's first invoice fails (#{shape})" do
        fail_payment(billing_reason: "subscription_create", **invoice_for("sub_new", shape))

        expect(snapshot).to eq(untouched)
        expect(visit_campaigns).to have_http_status(:ok)
      end
    end

    it "leaves a free subscription alone when a one-off invoice fails" do
      fail_payment(billing_reason: "manual")

      expect(snapshot).to eq(untouched)
    end

    it "upgrades once the new subscription goes from incomplete to active" do
      deliver("incomplete", subscription_id: "sub_new", type: "customer.subscription.created")
      deliver("active", subscription_id: "sub_new")

      expect(snapshot).to eq("status" => "active", "stripe_subscription_id" => "sub_new",
                             "subscription_plan_id" => plan("team", 2900).id, "user_count" => 3)
    end

    it "upgrades when the new subscription starts as a trial" do
      deliver("trialing", subscription_id: "sub_new", type: "customer.subscription.created",
                          trial_end: 14.days.from_now.to_i)

      expect(snapshot).to include("status" => "trialing", "stripe_subscription_id" => "sub_new")
    end

    it "keeps the replacement subscription when the one it replaced is deleted" do
      deliver("active", subscription_id: "sub_old")
      deliver("active", subscription_id: "sub_new")

      deliver("canceled", subscription_id: "sub_old", type: "customer.subscription.deleted")

      expect(snapshot).to include("status" => "active", "stripe_subscription_id" => "sub_new")
    end
  end

  describe "on another subscription of a customer whose workspace is past due" do
    let!(:subscription) { subscribe(status: :past_due, stripe_subscription_id: "sub_linked") }

    %w[incomplete incomplete_expired unpaid paused canceled].each do |stripe_status|
      it "keeps access when the other one is #{stripe_status}" do
        deliver(stripe_status, subscription_id: "sub_other")

        expect(subscription.reload).to have_attributes(status: "past_due", stripe_subscription_id: "sub_linked")
        expect(visit_campaigns).to have_http_status(:ok)
      end
    end
  end

  describe "on a failed invoice for a workspace whose local trial has expired" do
    let!(:subscription) { subscribe(status: :trialing, trial_ends_at: 1.day.ago) }

    it "does not give access back when the invoice is another subscription's" do
      fail_payment(billing_reason: "subscription_create", subscription: "sub_new")

      expect(subscription.reload.status).to eq("trialing")
      expect(visit_campaigns).to have_http_status(:payment_required)
    end

    it "does not give access back when the invoice has no subscription" do
      fail_payment(billing_reason: "manual")

      expect(subscription.reload.status).to eq("trialing")
      expect(visit_campaigns).to have_http_status(:payment_required)
    end
  end

  describe "on a new subscription for a workspace whose access has lapsed" do
    let!(:subscription) { subscribe(status: :canceled, stripe_subscription_id: "sub_old") }

    it "follows the new subscription until it is paid" do
      deliver("incomplete", subscription_id: "sub_new", type: "customer.subscription.created")

      expect(subscription.reload).to have_attributes(status: "incomplete", stripe_subscription_id: "sub_new")
      expect(visit_campaigns).to have_http_status(:payment_required)

      deliver("active", subscription_id: "sub_new")

      expect(visit_campaigns).to have_http_status(:ok)
    end
  end
end
