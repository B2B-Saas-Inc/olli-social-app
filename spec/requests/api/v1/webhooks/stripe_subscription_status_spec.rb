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

  def visit_campaigns
    get "/v1/workspaces/#{workspace.id}/campaigns", headers: headers
    response
  end

  describe "on the subscription the workspace is linked to" do
    let!(:subscription) { subscribe(stripe_subscription_id: "sub_linked") }

    {
      "unpaid" => "past_due",
      "paused" => "incomplete",
      "a_status_added_later" => "incomplete",
      "past_due" => "past_due",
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

    it "keeps a customer out when retries run out and past_due becomes unpaid" do
      deliver("past_due", subscription_id: "sub_linked")
      deliver("unpaid", subscription_id: "sub_linked")

      expect(visit_campaigns).to have_http_status(:payment_required)
    end

    %w[unpaid paused].each do |stripe_status|
      it "restores access when a #{stripe_status} subscription becomes active again" do
        deliver(stripe_status, subscription_id: "sub_linked")
        deliver("active", subscription_id: "sub_linked")

        expect(subscription.reload.status).to eq("active")
        expect(visit_campaigns).to have_http_status(:ok)
      end
    end

    it "stores a pause event from Stripe as no access" do
      deliver("paused", subscription_id: "sub_linked", type: "customer.subscription.updated")
      deliver("paused", subscription_id: "sub_linked", type: "customer.subscription.paused")

      expect(visit_campaigns).to have_http_status(:payment_required)
    end

    it "reports a status it does not know" do
      allow(Rails.error).to receive(:report).and_call_original

      deliver("a_status_added_later", subscription_id: "sub_linked")

      expect(Rails.error).to have_received(:report).with(
        an_object_having_attributes(message: /a_status_added_later/), hash_including(handled: true)
      )
    end
  end
end
