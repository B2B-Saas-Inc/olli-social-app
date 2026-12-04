# frozen_string_literal: true

require "rails_helper"

# Checking out. A checkout adds a Stripe subscription, so the plan must be a paid
# one on sale and the workspace must not already have a subscription still running.
RSpec.describe "Billing checkout", type: :request do
  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user) }
  let(:workspace) { create(:workspace, owner: user) }
  let!(:team) { create_plan("team", 9900) }
  let!(:free) { create_plan("free", 0) }
  let(:subscriptions_url) { "https://api.stripe.com/v1/subscriptions" }
  let(:sessions_url) { "https://api.stripe.com/v1/checkout/sessions" }

  # What Stripe was asked to check out, one hash of form fields per request.
  let(:sessions) { [] }
  # What Stripe already holds for the customer.
  let(:held) { [] }

  before do
    stub_request(:post, "https://api.stripe.com/v1/customers")
      .to_return(body: { id: "cus_checkout", object: "customer" }.to_json)
    # As Stripe does, leave canceled subscriptions out unless a status is asked for.
    stub_request(:get, subscriptions_url).with(query: hash_including("customer" => "cus_checkout"))
                                         .to_return do |request|
      asked = request.uri.query_values["status"]
      data = held.reject { |sub| asked.nil? && sub[:status] == "canceled" }
      { body: { object: "list", url: "/v1/subscriptions", has_more: false, data: data }.to_json }
    end
    stub_request(:get, sessions_url).with(query: hash_including({}))
                                    .to_return(body: { object: "list", has_more: false, data: [] }.to_json)
    stub_request(:post, sessions_url).to_return do |request|
      sessions << Rack::Utils.parse_nested_query(request.body)
      { body: { id: "cs_1", object: "checkout.session", url: "https://checkout.stripe.test/cs_1" }.to_json }
    end
    allow(PosthogService).to receive(:capture)
  end

  def create_plan(slug, price_cents, **attributes)
    SubscriptionPlan.create!({ name: slug.titleize, slug: slug, price_per_user_cents: price_cents,
                               stripe_price_id: "price_#{slug}", active: true, features: [],
                               limits: {} }.merge(attributes))
  end

  def stripe_subscription(status, id: "sub_held")
    { id: id, object: "subscription", customer: "cus_checkout", status: status }
  end

  def link_subscription(status, **attributes)
    WorkspaceSubscription.create!({ workspace: workspace, subscription_plan: team, status: status,
                                    stripe_customer_id: "cus_checkout", stripe_subscription_id: "sub_held",
                                    user_count: 1, price_per_user_cents: 9900 }.merge(attributes))
  end

  def request_checkout(body = { price_id: "price_team" }, as: headers)
    post "/v1/workspaces/#{workspace.id}/billing/checkout", params: body, headers: as, as: :json
  end

  def expect_checkout
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig("data", "checkout_url")).to eq("https://checkout.stripe.test/cs_1")
    expect(sessions.map { |fields| fields.slice("customer", "mode") })
      .to eq([{ "customer" => "cus_checkout", "mode" => "subscription" }])
    expect(sessions.first.dig("line_items", "0", "price")).to eq("price_team")
  end

  def expect_refusal(code)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "code")).to eq(code)
    expect(sessions).to be_empty
    expect(PosthogService).not_to have_received(:capture).with(hash_including(event: "checkout_started"))
  end

  it "checks out a paid plan" do
    request_checkout

    expect_checkout
    expect(PosthogService).to have_received(:capture).with(hash_including(event: "checkout_started"))
  end

  # Unknown, inactive and archived prices never matched an active plan.
  describe "the price" do
    it "refuses the free plan's" do
      request_checkout({ price_id: "price_free" })

      expect_refusal("INVALID_PLAN")
      expect(a_request(:any, /api\.stripe\.com/)).not_to have_been_made
    end

    it "refuses a plan with no price per user, which is sold by contacting sales" do
      create_plan("custom", 0)

      request_checkout({ price_id: "price_custom" })

      expect_refusal("INVALID_PLAN")
    end

    [{}, { price_id: nil }, { price_id: "" }].each do |body|
      it "is required, so #{body.inspect} cannot match a plan that has none" do
        free.update!(stripe_price_id: nil)
        create_plan("unpriced", 4900, stripe_price_id: nil)

        request_checkout(body)

        expect(response).to have_http_status(:bad_request)
        expect(a_request(:any, /api\.stripe\.com/)).not_to have_been_made
      end
    end
  end

  describe "a workspace whose subscription is still running" do
    %w[trialing active past_due unpaid].each do |status|
      it "is refused while it is #{status}" do
        link_subscription(status, trial_ends_at: 7.days.from_now)
        held << stripe_subscription(status)

        request_checkout

        expect_refusal("billing_error")
        expect(response.parsed_body.dig("error", "message")).to include("billing portal")
      end
    end

    # The local record can lag Stripe: a checkout whose webhook has not arrived,
    # a lost response, or a failed save.
    it "is refused when only Stripe knows of the subscription" do
      held << stripe_subscription("active", id: "sub_unlinked")

      request_checkout

      expect_refusal("billing_error")
    end

    it "is refused after starting a trial" do
      trial = stripe_subscription("trialing", id: "sub_trial")
      stub_request(:post, subscriptions_url).to_return do
        held << trial
        ends = 14.days.from_now.to_i
        { body: trial.merge(trial_end: ends, current_period_start: Time.current.to_i, current_period_end: ends).to_json }
      end
      post "/v1/workspaces/#{workspace.id}/billing/trial",
           params: { price_id: "price_team" }, headers: headers, as: :json
      expect(response).to have_http_status(:created)

      request_checkout

      expect_refusal("billing_error")
    end

    it "is found beyond the first page of subscriptions" do
      stub_request(:get, subscriptions_url).with(query: hash_including("customer" => "cus_checkout"))
                                           .to_return do |request|
        first = !request.uri.query_values.key?("starting_after")
        data = [first ? stripe_subscription("incomplete_expired", id: "sub_old") : stripe_subscription("active")]
        { body: { object: "list", url: "/v1/subscriptions", has_more: first, data: data }.to_json }
      end

      request_checkout

      expect_refusal("billing_error")
    end

    it "is not checked out when Stripe cannot say what it holds" do
      stub_request(:get, subscriptions_url).with(query: hash_including({}))
                                           .to_return(status: 500, body: { error: { message: "down" } }.to_json)

      request_checkout

      expect_refusal("billing_error")
    end
  end

  describe "a workspace with nothing left running" do
    # Local status, then what Stripe says of the same subscription.
    [%w[canceled canceled], %w[incomplete incomplete], %w[incomplete incomplete_expired],
     %w[incomplete paused]].each do |local, remote|
      it "can check out again when Stripe says its subscription is #{remote}" do
        link_subscription(local)
        held << stripe_subscription(remote)

        request_checkout

        expect_checkout
      end
    end

    # The deletion webhook has not arrived yet.
    it "can check out when Stripe has canceled what the record still calls active" do
      link_subscription("active")
      held << stripe_subscription("canceled")

      request_checkout

      expect_checkout
    end
  end
end
