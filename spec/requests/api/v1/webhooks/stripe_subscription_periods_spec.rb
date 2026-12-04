# frozen_string_literal: true

require "rails_helper"

# Where a signed subscription webhook gives the billing period depends on the
# endpoint's API version: on the subscription before 2025-03-31.basil, on each
# item from then on.
RSpec.describe "Stripe subscription billing period", type: :request do
  include ActiveJob::TestHelper

  let(:plan) do
    SubscriptionPlan.create!(name: "Team", slug: "team", price_per_user_cents: 9900, features: [], limits: {})
  end
  let!(:subscription) do
    WorkspaceSubscription.create!(
      workspace: create(:workspace), subscription_plan: plan, status: :active, user_count: 1,
      price_per_user_cents: 9900, stripe_customer_id: "cus_test", stripe_subscription_id: "sub_test",
      current_period_start: Time.utc(2025, 12, 1), current_period_end: Time.utc(2026, 1, 1)
    )
  end

  def period(starts, ends)
    { current_period_start: starts.to_i, current_period_end: ends.to_i }
  end

  def item(id, **fields)
    { id: id, object: "subscription_item", quantity: 1, price: { id: "price_#{id}", object: "price" } }.merge(fields)
  end

  def deliver(items:, type: "customer.subscription.updated", **fields)
    object = { id: "sub_test", object: "subscription", customer: "cus_test", status: "active",
               items: { object: "list", data: items } }.merge(fields)
    body = { id: "evt_#{SecureRandom.hex(8)}", object: "event", type: type, data: { object: object } }.to_json
    timestamp = Time.current
    signature = Stripe::Webhook::Signature.compute_signature(timestamp, body, ENV.fetch("STRIPE_WEBHOOK_SECRET"))

    perform_enqueued_jobs(only: StripeWebhookJob) do
      post "/v1/webhooks/stripe", params: body, headers: {
        "Content-Type" => "application/json",
        "Stripe-Signature" => Stripe::Webhook::Signature.generate_header(timestamp, signature)
      }
    end
    expect(response).to have_http_status(:ok)
  end

  def stored_period
    subscription.reload.values_at(:current_period_start, :current_period_end)
  end

  it "reads it from the subscription (before 2025-03-31.basil)" do
    deliver(items: [item("si_one")], **period(Time.utc(2026, 1, 1), Time.utc(2026, 2, 1)))

    expect(stored_period).to eq([Time.utc(2026, 1, 1), Time.utc(2026, 2, 1)])
  end

  it "reads it from the item (2025-03-31.basil and later)" do
    deliver(items: [item("si_one", **period(Time.utc(2026, 1, 1), Time.utc(2026, 2, 1)))])

    expect(stored_period).to eq([Time.utc(2026, 1, 1), Time.utc(2026, 2, 1)])
  end

  # A yearly item and a monthly one, a month after both started.
  [%i[yearly monthly], %i[monthly yearly]].each do |order|
    it "takes the latest start and the earliest end when items differ (#{order.join(" first, then ")})" do
      items = {
        yearly: item("si_yearly", **period(Time.utc(2026, 1, 1), Time.utc(2027, 1, 1))),
        monthly: item("si_monthly", **period(Time.utc(2026, 2, 1), Time.utc(2026, 3, 1)))
      }

      deliver(items: items.values_at(*order))

      expect(stored_period).to eq([Time.utc(2026, 2, 1), Time.utc(2026, 3, 1)])
    end
  end

  it "stores it when the subscription is deleted" do
    deliver(items: [item("si_one", **period(Time.utc(2026, 1, 1), Time.utc(2026, 2, 1)))],
            type: "customer.subscription.deleted", status: "canceled")

    expect(subscription.reload).to be_status_canceled
    expect(stored_period).to eq([Time.utc(2026, 1, 1), Time.utc(2026, 2, 1)])
  end

  {
    "no items" => [],
    "items without one" => [{ id: "si_one", object: "subscription_item" }]
  }.each do |name, items|
    it "keeps the stored period when the payload gives none and has #{name}" do
      deliver(items: items)

      expect(stored_period).to eq([Time.utc(2025, 12, 1), Time.utc(2026, 1, 1)])
    end
  end
end
