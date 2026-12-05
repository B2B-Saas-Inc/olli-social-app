# frozen_string_literal: true

require "rails_helper"

# A plan can be sold by the month and by the year. The yearly price is stored on
# the plan; until one is, nothing about yearly billing is offered.
RSpec.describe "Yearly billing", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:headers) { auth_headers_for(user) }
  let!(:free) do
    SubscriptionPlan.create!(name: "Free", slug: "free", price_per_user_cents: 0, active: true,
                             features: [], limits: {})
  end
  let!(:team) do
    SubscriptionPlan.create!(name: "Team", slug: "team", price_per_user_cents: 9900, active: true,
                             features: [], limits: {}, stripe_price_id: "price_month",
                             annual_stripe_price_id: "price_year", annual_price_cents: 99_000)
  end
  let(:record) do
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: free, status: :active,
                                  stripe_customer_id: "cus_1", user_count: 1, price_per_user_cents: 0)
  end
  # The form fields of what Stripe was asked to create.
  let(:checkouts) { [] }
  let(:subscriptions) { [] }
  let(:configurations) { [] }

  def stripe_list(path)
    stub_request(:get, "https://api.stripe.com/v1/#{path}").with(query: hash_including({}))
                                                           .to_return(body: { object: "list", has_more: false,
                                                                              data: [] }.to_json)
  end

  def stripe_post(path, received, response)
    stub_request(:post, "https://api.stripe.com/v1/#{path}").to_return do |request|
      received << Rack::Utils.parse_nested_query(request.body)
      { body: response.to_json }
    end
  end

  def stripe_price(id, product)
    stub_request(:get, "https://api.stripe.com/v1/prices/#{id}")
      .to_return(body: { id: id, object: "price", product: product }.to_json)
  end

  before do
    record
    stripe_list("checkout/sessions")
    stripe_list("subscriptions")
    stripe_post("checkout/sessions", checkouts,
                id: "cs_1", object: "checkout.session", url: "https://checkout.stripe.test/pay")
    stripe_post("subscriptions", subscriptions,
                id: "sub_1", object: "subscription", status: "trialing", trial_end: 14.days.from_now.to_i,
                current_period_start: Time.current.to_i, current_period_end: 14.days.from_now.to_i)
  end

  def billing
    get "/v1/workspaces/#{workspace.id}/billing", headers: headers
    expect(response).to have_http_status(:ok)
    response.parsed_body.fetch("data")
  end

  def start(action, price_id)
    post "/v1/workspaces/#{workspace.id}/billing/#{action}", params: { price_id: price_id },
                                                             headers: headers, as: :json
  end

  describe "what is offered" do
    it "lists a plan's yearly price beside the monthly one" do
      plan = billing.fetch("plans").find { |row| row["slug"] == "team" }

      expect(plan).to include("stripe_price_id" => "price_month", "annual_stripe_price_id" => "price_year",
                              "annual_price_cents" => 99_000)
    end

    it "lists none for a plan that has no yearly price" do
      team.update!(annual_stripe_price_id: nil, annual_price_cents: nil)

      plan = billing.fetch("plans").find { |row| row["slug"] == "team" }

      expect(plan.values_at("annual_stripe_price_id", "annual_price_cents")).to eq([nil, nil])
    end

    it "says how often the current subscription bills" do
      record.update!(subscription_plan: team, billing_interval: "year")

      expect(billing["billing_interval"]).to eq("year")
    end
  end

  describe "checkout" do
    it "sells the yearly price when that is the one asked for, with a seat per member" do
      create(:workspace_membership, workspace: workspace)

      start("checkout", "price_year")

      expect(response).to have_http_status(:ok)
      expect(checkouts.sole.dig("line_items", "0")).to eq("price" => "price_year", "quantity" => "2")
    end

    it "still sells the monthly price" do
      start("checkout", "price_month")

      expect(checkouts.sole.dig("line_items", "0", "price")).to eq("price_month")
    end

    it "refuses a price no plan on sale carries" do
      start("checkout", "price_other")

      expect(response).to have_http_status(:unprocessable_content)
      expect(checkouts).to be_empty
    end

    it "starts a trial on the yearly price and records that it bills yearly" do
      start("trial", "price_year")

      expect(response).to have_http_status(:created)
      expect(subscriptions.sole.dig("items", "0", "price")).to eq("price_year")
      expect(record.reload).to have_attributes(subscription_plan: team, billing_interval: "year")
    end

    it "records a monthly trial as monthly" do
      start("trial", "price_month")

      expect(record.reload.billing_interval).to eq("month")
    end
  end

  describe "Stripe's webhook" do
    def sync(price_id, recurring: nil)
      price = { "id" => price_id }
      price["recurring"] = recurring if recurring
      StripeIntegration::BillingService.new(workspace).sync_subscription(
        "id" => "sub_1", "customer" => "cus_1", "status" => "active",
        "items" => { "data" => [{ "price" => price, "quantity" => 4 }] }
      )
      record.reload
    end

    it "puts a yearly subscriber on the plan, with the seats Stripe bills" do
      expect(sync("price_year", recurring: { "interval" => "year" }))
        .to have_attributes(subscription_plan: team, billing_interval: "year", user_count: 4)
    end

    it "tells the interval from the plan's prices when the payload does not give it" do
      expect(sync("price_year").billing_interval).to eq("year")
      expect(sync("price_month").billing_interval).to eq("month")
    end

    it "keeps the stored interval for a price it cannot place" do
      record.update!(billing_interval: "year")

      expect(sync("price_unknown").billing_interval).to eq("year")
    end
  end

  describe "customer portal" do
    before do
      record.update!(subscription_plan: team)
      stripe_post("billing_portal/configurations", configurations,
                  id: "bpc_1", object: "billing_portal.configuration")
      stripe_post("billing_portal/sessions", [],
                  id: "bps_1", object: "billing_portal.session", url: "https://billing.stripe.test/session")
    end

    def portal_products
      post "/v1/workspaces/#{workspace.id}/billing/portal", headers: headers, as: :json
      expect(response).to have_http_status(:ok)
      configurations.sole.dig("features", "subscription_update", "products").values
                    .map { |row| [row["product"], row["prices"].values] }
    end

    it "offers both prices of a product, so a customer can switch between them" do
      stripe_price("price_month", "prod_team")
      stripe_price("price_year", "prod_team")

      expect(portal_products).to eq([["prod_team", %w[price_month price_year]]])
    end

    it "lists a yearly price that has a product of its own under that product" do
      stripe_price("price_month", "prod_team")
      stripe_price("price_year", "prod_yearly")

      expect(portal_products).to eq([["prod_team", ["price_month"]], ["prod_yearly", ["price_year"]]])
    end
  end

  describe "an administrator's plan change" do
    let(:other) do
      SubscriptionPlan.create!(name: "Scale", slug: "scale", price_per_user_cents: 19_900, active: true,
                               features: [], limits: {}, stripe_price_id: "price_scale_month",
                               annual_stripe_price_id: "price_scale_year", annual_price_cents: 199_000)
    end
    let(:updates) { [] }

    before do
      record.update!(subscription_plan: team, stripe_subscription_id: "sub_1", billing_interval: "year")
      stub_request(:get, "https://api.stripe.com/v1/subscriptions/sub_1")
        .to_return(body: { id: "sub_1", object: "subscription",
                           items: { object: "list", data: [{ id: "si_1", object: "subscription_item" }] } }.to_json)
      stripe_post("subscriptions/sub_1", updates, id: "sub_1", object: "subscription")
    end

    it "keeps a yearly subscriber on the new plan's yearly price" do
      StripeIntegration::BillingService.new(workspace).admin_update_subscription(plan: other)

      expect(updates.sole.dig("items", "0", "price")).to eq("price_scale_year")
    end
  end

  describe "the plan itself" do
    it "needs a yearly price id and amount together" do
      expect(team.tap { |plan| plan.annual_price_cents = nil }).not_to be_valid
      expect(team.tap { |plan| plan.assign_attributes(annual_price_cents: 99_000, annual_stripe_price_id: "") })
        .not_to be_valid
    end

    it "does not take its monthly price as the yearly one" do
      team.annual_stripe_price_id = "price_month"

      expect(team).not_to be_valid
    end

    it "can be given a yearly price by a superadmin" do
      team.update!(annual_stripe_price_id: nil, annual_price_cents: nil)
      admin = create(:user, :superadmin)

      patch "/v1/admin/subscription_plans/#{team.id}",
            params: { subscription_plan: { annual_stripe_price_id: "price_year", annual_price_cents: 99_000 } },
            headers: auth_headers_for(admin), as: :json

      expect(response).to have_http_status(:ok)
      expect(team.reload).to have_attributes(annual_stripe_price_id: "price_year", annual_price_cents: 99_000)
    end
  end
end
