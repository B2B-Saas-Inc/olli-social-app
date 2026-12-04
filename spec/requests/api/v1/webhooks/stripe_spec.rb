# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Stripe webhook", type: :request do
  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:plan) do
    SubscriptionPlan.create!(name: "Team", slug: "team", price_per_user_cents: 9900, features: [], limits: {})
  end
  let!(:subscription) do
    WorkspaceSubscription.create!(
      workspace: workspace, subscription_plan: plan, status: :active, user_count: 1,
      price_per_user_cents: 9900, stripe_customer_id: "cus_test", stripe_subscription_id: "sub_test"
    )
  end

  def deliver(type, object, id: "evt_test", signed_with: ENV.fetch("STRIPE_WEBHOOK_SECRET"))
    body = { id: id, object: "event", type: type, data: { object: object } }.to_json
    timestamp = Time.current.to_i
    signature = OpenSSL::HMAC.hexdigest("SHA256", signed_with, "#{timestamp}.#{body}")

    perform_enqueued_jobs(only: StripeWebhookJob) do
      post "/v1/webhooks/stripe", params: body, headers: {
        "Content-Type" => "application/json",
        "Stripe-Signature" => "t=#{timestamp},v1=#{signature}"
      }
    end
  end

  def subscription_object(**changes)
    { id: "sub_test", object: "subscription", customer: "cus_test", status: "active" }.merge(changes)
  end

  def invoice_object(**changes)
    { id: "in_test", object: "invoice", customer: "cus_test", amount_paid: 9900, amount_due: 9900 }.merge(changes)
  end

  def items(price_or_plan)
    { object: "list", data: [{ id: "si_test", object: "subscription_item" }.merge(price_or_plan)] }
  end

  def expect_refused
    expect(response).to have_http_status(:bad_request)
    expect(response.parsed_body.dig("error", "message")).to eq("Payload contains a null byte")
    expect(enqueued_jobs).to be_empty
    expect(performed_jobs).to be_empty
  end

  describe "a signed event with a null byte in a value the job reads" do
    it "refuses one in the event id" do
      deliver("customer.subscription.updated", subscription_object, id: "evt_\u0000")

      expect_refused
    end

    {
      "subscription id" => { id: "sub_\u0000" },
      "customer" => { customer: "cus_\u0000" },
      "status" => { status: "active\u0000" }
    }.each do |name, change|
      it "refuses one in the #{name}" do
        deliver("customer.subscription.updated", subscription_object(**change))

        expect_refused
      end
    end

    %w[price plan].each do |key|
      it "refuses one in the item's #{key} id" do
        deliver("customer.subscription.updated",
                subscription_object(items: items(key.to_sym => { id: "price_\u0000", object: key })))

        expect_refused
      end
    end

    it "refuses one in the invoice URL" do
      deliver("invoice.payment_failed", invoice_object(hosted_invoice_url: "https://stripe.test/\u0000"))

      expect_refused
      expect(subscription.reload).to be_active
    end

    {
      "subscription" => { subscription: "sub_\u0000" },
      "parent's subscription" => { parent: { subscription_details: { subscription: "sub_\u0000" } } }
    }.each do |name, change|
      it "refuses one in the invoice's #{name}" do
        deliver("invoice.payment_failed", invoice_object(**change))

        expect_refused
        expect(subscription.reload).to be_active
      end
    end

    {
      "workspace id" => ->(id) { { metadata: { workspace_id: "#{id}\u0000" } } },
      "subscription" => ->(id) { { subscription: "sub_\u0000", metadata: { workspace_id: id } } }
    }.each do |name, change|
      it "refuses one in a checkout session's #{name}" do
        deliver("checkout.session.completed", { id: "cs_test", object: "checkout.session" }.merge(change.call(workspace.id)))

        expect_refused
      end
    end
  end

  # A billing event is not turned away over text nobody stores.
  it "processes an event with a null byte only in a value the job does not read" do
    deliver("invoice.payment_succeeded", invoice_object(customer_name: "Ada\u0000"))

    expect(response).to have_http_status(:ok)
    expect(workspace.invoices.sole).to have_attributes(stripe_invoice_id: "in_test", status: "paid")
  end

  it "accepts an object shaped unlike the ones it reads" do
    deliver("some.other_event", { id: "obj_test", object: "thing", items: ["a"], metadata: "none" })

    expect(response).to have_http_status(:ok)
  end

  it "answers a bad signature before looking for a null byte" do
    deliver("customer.subscription.updated", subscription_object(customer: "cus_\u0000"), signed_with: "wrong")

    expect(response).to have_http_status(:unauthorized)
    expect(enqueued_jobs).to be_empty
  end
end
