# frozen_string_literal: true

require "rails_helper"

# What each extra user costs is read from the plan's Stripe prices, so the
# billing page shows what Stripe will charge rather than a figure kept here.
RSpec.describe "Billing seat pricing", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  before do
    Rack::Attack.cache.store
    allow(Rails).to receive(:cache).and_return(cache)
    SubscriptionPlan.create!(name: "Free", slug: "free", price_per_user_cents: 0, active: true,
                             features: [], limits: {})
    SubscriptionPlan.create!(name: "Team", slug: "team", price_per_user_cents: 9900, active: true,
                             features: [], limits: {}, stripe_price_id: "price_month",
                             annual_stripe_price_id: "price_year", annual_price_cents: 99_000)
  end

  def tiered_price(id, interval, flat, per_seat)
    stub_request(:get, %r{\Ahttps://api\.stripe\.com/v1/prices/#{id}})
      .to_return(body: { id: id, object: "price", currency: "usd", billing_scheme: "tiered",
                         tiers_mode: "graduated", recurring: { interval: interval },
                         tiers: [{ up_to: 3, flat_amount: flat, unit_amount: 0 },
                                 { up_to: nil, flat_amount: nil, unit_amount: per_seat }] }.to_json)
  end

  def team_plan
    get "/v1/workspaces/#{workspace.id}/billing", headers: auth_headers_for(user)
    response.parsed_body.dig("data", "plans").find { |plan| plan["slug"] == "team" }
  end

  it "gives each price's included users and extra-user price as Stripe sets them" do
    tiered_price("price_month", "month", 9900, 3100)
    tiered_price("price_year", "year", 99_000, 31_000)

    expect(team_plan["seat_pricing"]).to eq(
      "month" => { "currency" => "usd", "interval" => "month", "included_seats" => 3, "extra_seat_cents" => 3100 },
      "year" => { "currency" => "usd", "interval" => "year", "included_seats" => 3, "extra_seat_cents" => 31_000 }
    )
  end

  it "reads each price from Stripe once, as a price's amounts never change" do
    tiered_price("price_month", "month", 9900, 2900)
    tiered_price("price_year", "year", 99_000, 29_000)

    2.times { team_plan }

    expect(a_request(:get, %r{/v1/prices/price_month})).to have_been_made.once
  end

  it "still loads the page, without seat prices, when Stripe can't be read" do
    expect(team_plan["seat_pricing"]).to eq("month" => nil, "year" => nil)
    expect(response).to have_http_status(:ok)
  end
end
