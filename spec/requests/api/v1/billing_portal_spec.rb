# frozen_string_literal: true

require "rails_helper"

# The customer portal is where a workspace changes its seats, including during a
# trial. Stripe's default is that a change made then ends the trial and charges
# at once, so the portal the app sets up has to say otherwise.
RSpec.describe "Billing portal", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  # The form fields of each portal configuration Stripe was asked to create.
  let(:configurations) { [] }
  let(:sessions) { [] }

  before do
    team = SubscriptionPlan.create!(name: "Team", slug: "team", price_per_user_cents: 9900, active: true,
                                    features: [], limits: {}, stripe_price_id: "price_team")
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: team, status: :trialing,
                                  trial_ends_at: 10.days.from_now, stripe_customer_id: "cus_1",
                                  stripe_subscription_id: "sub_1", user_count: 1, price_per_user_cents: 9900)
    stub_request(:get, "https://api.stripe.com/v1/prices/price_team")
      .to_return(body: { id: "price_team", object: "price", product: "prod_team" }.to_json)
    stub_stripe_post("billing_portal/configurations", configurations,
                     id: "bpc_1", object: "billing_portal.configuration")
    stub_stripe_post("billing_portal/sessions", sessions,
                     id: "bps_1", object: "billing_portal.session", url: "https://billing.stripe.test/session")
  end

  def stub_stripe_post(path, received, response)
    stub_request(:post, "https://api.stripe.com/v1/#{path}").to_return do |request|
      received << Rack::Utils.parse_nested_query(request.body)
      { body: response.to_json }
    end
  end

  def open_portal
    post "/v1/workspaces/#{workspace.id}/billing/portal", headers: auth_headers_for(user), as: :json
    expect(response).to have_http_status(:ok)
  end

  it "keeps a trial running when its seats or plan are changed" do
    open_portal

    expect(configurations.sole.dig("features", "subscription_update", "trial_update_behavior"))
      .to eq("continue_trial")
  end

  # Stripe refuses a configuration that allows subscription changes without it.
  it "lets the customer change the payment method alongside the subscription" do
    open_portal

    expect(configurations.sole.dig("features", "payment_method_update", "enabled")).to eq("true")
  end

  it "opens the portal with the configuration it created" do
    open_portal

    expect(sessions.sole).to include("customer" => "cus_1", "configuration" => "bpc_1")
  end
end
