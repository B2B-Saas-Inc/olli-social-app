# frozen_string_literal: true

require "rails_helper"

# A trial may only be started on a price we sell. Added in 62342c8 and lost in
# merge 2bc17b1: any price in the Stripe account was subscribed to, and one we
# have no plan for then raised after Stripe had created the subscription.
RSpec.describe "Billing trial price", type: :request do
  let(:workspace) { create(:workspace) }
  let(:headers) { auth_headers_for(workspace.owner) }

  before do
    create_plan("free", price: nil, cents: 0)
    create_plan("team", price: "price_team_test", cents: 9900)
    create_plan("retired", price: "price_retired_test", cents: 100, active: false)
    create_plan("archived", price: "price_archived_test", cents: 100, archived_at: 1.day.ago)

    stub_request(:post, "https://api.stripe.com/v1/customers")
      .to_return(status: 200, body: { id: "cus_test" }.to_json)
    stub_request(:get, "https://api.stripe.com/v1/subscriptions").with(query: hash_including({}))
                                                                 .to_return(body: { object: "list", has_more: false, data: [] }.to_json)
    stub_request(:get, "https://api.stripe.com/v1/checkout/sessions").with(query: hash_including({}))
                                                                     .to_return(body: { object: "list", has_more: false, data: [] }.to_json)
    stub_request(:post, "https://api.stripe.com/v1/subscriptions")
      .to_return(status: 200, body: { id: "sub_test", trial_end: 14.days.from_now.to_i,
                                      current_period_start: Time.current.to_i,
                                      current_period_end: 30.days.from_now.to_i }.to_json)
  end

  def create_plan(slug, price:, cents:, active: true, archived_at: nil)
    plan = SubscriptionPlan.find_or_initialize_by(slug: slug)
    plan.update!(name: slug.titleize, stripe_price_id: price, price_per_user_cents: cents,
                 active: active, archived_at: archived_at, features: [], limits: {})
  end

  def start_trial(price_id)
    post "/v1/workspaces/#{workspace.slug}/billing/trial", params: { price_id: price_id }, headers: headers, as: :json
  end

  {
    "a price we have no plan for" => "price_somebody_elses",
    "an inactive plan's price" => "price_retired_test",
    "an archived plan's price" => "price_archived_test"
  }.each do |description, price_id|
    it "refuses #{description} without calling Stripe" do
      start_trial(price_id)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("INVALID_PLAN")
      expect(a_request(:any, /api\.stripe\.com/)).not_to have_been_made
    end
  end

  it "starts a trial on an active plan's price" do
    start_trial("price_team_test")

    expect(response).to have_http_status(:created)
    expect(workspace.reload.workspace_subscription).to have_attributes(
      status: "trialing", subscription_plan: SubscriptionPlan.find_by(slug: "team")
    )
  end
end
