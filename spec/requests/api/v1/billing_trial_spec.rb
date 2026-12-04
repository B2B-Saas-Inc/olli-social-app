# frozen_string_literal: true

require "rails_helper"

# Starting a trial. The server decides what the workspace gets: the plan must be
# a paid one on sale, the length is fixed, and a workspace has one trial.
RSpec.describe "Billing trial", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user) }
  let(:workspace) { create(:workspace, owner: user) }
  let!(:team) { create_plan("team", 9900) }
  let!(:free) { create_plan("free", 0) }
  let(:subscriptions_url) { "https://api.stripe.com/v1/subscriptions" }

  # What Stripe was asked to create, one hash of form fields per request.
  let(:created) { [] }
  # What Stripe already holds for the customer.
  let(:held) { [] }

  before do
    free.update!(stripe_price_id: "price_free")
    stub_request(:post, "https://api.stripe.com/v1/customers")
      .to_return(body: { id: "cus_trial", object: "customer" }.to_json)
    stub_request(:get, subscriptions_url).with(query: hash_including({}))
                                         .to_return { { body: { object: "list", has_more: false, data: held }.to_json } }
    stub_request(:get, "https://api.stripe.com/v1/checkout/sessions").with(query: hash_including({}))
                                                                     .to_return(body: { object: "list", has_more: false, data: [] }.to_json)
    stub_request(:post, subscriptions_url).to_return do |request|
      fields = Rack::Utils.parse_nested_query(request.body)
      created << fields
      days = Integer(fields.fetch("trial_period_days"))
      { body: stripe_subscription("sub_#{created.size}", trial_end: days.days.from_now.to_i).to_json }
    end
  end

  def create_plan(slug, price_cents, **attributes)
    SubscriptionPlan.create!({ name: slug.titleize, slug: slug, price_per_user_cents: price_cents,
                               stripe_price_id: "price_#{slug}", active: true, features: [],
                               limits: {} }.merge(attributes))
  end

  def stripe_subscription(id, trial_end:)
    { id: id, object: "subscription", customer: "cus_trial", status: "trialing", trial_end: trial_end,
      current_period_start: Time.current.to_i, current_period_end: trial_end }
  end

  def hold(id, status)
    held << stripe_subscription(id, trial_end: 1.day.from_now.to_i).merge(status: status)
  end

  def request_trial(body = { price_id: "price_team" }, as: headers)
    post "/v1/workspaces/#{workspace.id}/billing/trial", params: body, headers: as, as: :json
  end

  def expect_refusal(code)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "code")).to eq(code)
    expect(created).to be_empty
  end

  it "starts a 14-day trial of the plan" do
    freeze_time do
      request_trial

      expect(response).to have_http_status(:created)
      expect(created.map { |fields| fields.slice("customer", "trial_period_days") })
        .to eq([{ "customer" => "cus_trial", "trial_period_days" => "14" }])
      expect(created.first.dig("items", "0", "price")).to eq("price_team")
      expect(workspace.reload.workspace_subscription).to have_attributes(
        status: "trialing", subscription_plan: team, stripe_subscription_id: "sub_1",
        trial_ends_at: 14.days.from_now.change(usec: 0)
      )
    end
  end

  # A trial starts without a card. One that reaches its end without one stops
  # there, and does not become an unpaid invoice on a workspace that keeps access.
  it "asks Stripe to cancel a trial that ends with no payment method" do
    request_trial

    expect(created.first.dig("trial_settings", "end_behavior")).to eq("missing_payment_method" => "cancel")
    expect(created.first.dig("payment_settings", "save_default_payment_method")).to eq("on_subscription")
  end

  [730, 15, 1, 0, -1, "forever", nil].each do |requested|
    it "ignores a requested trial length of #{requested.inspect}" do
      request_trial({ price_id: "price_team", trial_days: requested })

      expect(response).to have_http_status(:created)
      expect(created.pluck("trial_period_days")).to eq(["14"])
    end
  end

  # Unknown, inactive and archived prices are in billing_trial_price_spec.rb.
  describe "the price" do
    it "refuses the free plan's" do
      request_trial({ price_id: "price_free" })

      expect_refusal("INVALID_PLAN")
    end

    it "is required" do
      create_plan("unpriced", 4900, stripe_price_id: nil)

      request_trial({})

      expect(response).to have_http_status(:bad_request)
      expect(created).to be_empty
    end
  end

  describe "a second trial" do
    it "is refused while the first is running" do
      request_trial
      created.clear

      request_trial

      expect_refusal("billing_error")
    end

    %i[canceled unpaid incomplete past_due active].each do |status|
      it "is refused once the first has left the workspace #{status}" do
        request_trial
        workspace.workspace_subscription.update!(status: status, trial_ends_at: 1.day.ago)
        created.clear

        request_trial

        expect_refusal("billing_error")
      end
    end

    # The local record can lag Stripe: a lost response, a failed save, or a
    # checkout whose webhook has not arrived.
    %w[trialing active past_due unpaid paused canceled incomplete a_status_added_later].each do |status|
      it "is refused when Stripe already holds a #{status} subscription the workspace is not linked to" do
        hold("sub_unlinked", status)

        request_trial

        expect_refusal("billing_error")
        expect(a_request(:get, subscriptions_url)
          .with(query: hash_including("customer" => "cus_trial", "status" => "all"))).to have_been_made
      end
    end

    it "is not started when Stripe cannot say what it already holds" do
      stub_request(:get, subscriptions_url).with(query: hash_including({}))
                                           .to_return(status: 500, body: { error: { message: "down" } }.to_json)

      request_trial

      expect_refusal("billing_error")
    end
  end

  # A first payment that never succeeds, such as a 3-D Secure payment left
  # unfinished in Checkout, ends the subscription as incomplete_expired: its
  # invoice is voided and the customer is never billed.
  # https://docs.stripe.com/billing/subscriptions/overview#subscription-statuses
  describe "a subscription whose first payment never succeeded" do
    # Stripe's list, one array of subscriptions for each request.
    def hold_in_pages(*pages)
      stub_request(:get, subscriptions_url).with(query: hash_including({})).to_return do |request|
        after = request.uri.query_values["starting_after"]
        index = after ? pages.index { |page| page.last[:id] == after } + 1 : 0
        { body: { object: "list", url: "/v1/subscriptions", has_more: index + 1 < pages.size,
                  data: pages[index] }.to_json }
      end
    end

    def given_up(id)
      stripe_subscription(id, trial_end: nil).merge(status: "incomplete_expired")
    end

    it "does not count as the workspace's one subscription" do
      hold("sub_given_up", "incomplete_expired")

      request_trial

      expect(response).to have_http_status(:created)
      expect(workspace.reload.workspace_subscription).to have_attributes(status: "trialing",
                                                                         stripe_subscription_id: "sub_1")
    end

    it "does not hide an earlier subscription further down Stripe's list" do
      hold_in_pages([given_up("sub_a")], [given_up("sub_b")],
                    [stripe_subscription("sub_c", trial_end: 1.day.ago.to_i).merge(status: "canceled")])

      request_trial

      expect_refusal("billing_error")
    end

    it "does not count however many there are" do
      hold_in_pages([given_up("sub_a")], [given_up("sub_b")])

      request_trial

      expect(response).to have_http_status(:created)
      expect(a_request(:get, subscriptions_url)
        .with(query: hash_including("starting_after" => "sub_a"))).to have_been_made
    end

    # A webhook links a record that gives no access to a new subscription before
    # it is paid, and leaves it linked when the payment never succeeds.
    context "when the record is linked to it" do
      let!(:record) do
        WorkspaceSubscription.create!(workspace: workspace, subscription_plan: team, status: :incomplete,
                                      stripe_customer_id: "cus_trial", stripe_subscription_id: "sub_linked",
                                      user_count: 1, price_per_user_cents: 9900)
      end

      def expect_record_kept
        expect_refusal("billing_error")
        expect(record.reload).to have_attributes(status: "incomplete", stripe_subscription_id: "sub_linked")
      end

      it "starts the trial" do
        hold("sub_linked", "incomplete_expired")

        request_trial

        expect(response).to have_http_status(:created)
        expect(record.reload).to have_attributes(status: "trialing", stripe_subscription_id: "sub_1")
      end

      # The record stores each of these as incomplete too.
      %w[incomplete paused].each do |status|
        it "is refused when Stripe says it is #{status}" do
          hold("sub_linked", status)

          request_trial

          expect_record_kept
        end
      end

      it "is refused when the customer has used another" do
        hold("sub_linked", "incomplete_expired")
        hold("sub_old", "canceled")

        request_trial

        expect_record_kept
      end

      it "is refused when Stripe does not list it for the customer" do
        hold("sub_elsewhere", "incomplete_expired")

        request_trial

        expect_record_kept
      end
    end
  end

  it "refuses a member who is not an admin" do
    member = create(:user)
    create(:workspace_membership, user: member, workspace: workspace)

    request_trial(as: auth_headers_for(member))

    expect(response).to have_http_status(:forbidden)
    expect(created).to be_empty
  end

  # Two requests at once, such as a double click, each on its own connection.
  # Truncation, because threads cannot see rows inside the suite's transaction.
  describe "requested twice at the same moment", :truncation do
    def request_in_thread(path, sent_headers)
      Thread.new do
        session = ActionDispatch::Integration::Session.new(Rails.application)
        session.post(path, params: { price_id: "price_team" }, headers: sent_headers, as: :json)
        session.response.status
      end
    end

    it "starts one trial" do
      WorkspaceSubscription.create!(workspace: workspace, subscription_plan: free, status: :active,
                                    stripe_customer_id: "cus_trial", user_count: 1, price_per_user_cents: 0)
      path = "/v1/workspaces/#{workspace.id}/billing/trial"
      sent_headers = headers
      arrived = Queue.new
      stub_request(:post, subscriptions_url).to_return do |request|
        created << Rack::Utils.parse_nested_query(request.body)
        arrived << true
        # Hold the first request in Stripe long enough for the second to get here too.
        sleep 1
        { body: stripe_subscription("sub_#{created.size}", trial_end: 14.days.from_now.to_i).to_json }
      end

      first = request_in_thread(path, sent_headers)
      expect(arrived.pop(timeout: 30)).to be(true), "the first request never reached Stripe"
      second = request_in_thread(path, sent_headers)

      expect([first.value, second.value]).to eq([201, 422])
      expect(created.size).to eq(1)
    end
  end
end
