# frozen_string_literal: true

require "rails_helper"

# A Checkout page stays payable until Stripe expires it, and each one paid adds a
# subscription. So a workspace has at most one open, and none once a trial starts.
RSpec.describe "Billing open checkout pages", type: :request do
  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user) }
  let(:workspace) { create(:workspace, owner: user) }
  let!(:free) { create_plan("free", 0) }

  # What Stripe holds.
  let(:customers) { [] }
  let(:pages) { [] }
  let(:subscriptions) { [] }
  # How many Checkout Sessions Stripe puts on one page of its list.
  let(:list_size) { 100 }

  before do
    create_plan("team", 9900)
    stub_request(:post, "https://api.stripe.com/v1/customers").to_return { { body: add_customer.to_json } }
    stub_request(:get, sessions_url).with(query: hash_including({})).to_return { |request| list_pages(request) }
    stub_request(:post, sessions_url).to_return { |request| { body: add_page(request).to_json } }
    stub_request(:post, expire_url).to_return { |request| expire_page(request) }
    stub_request(:get, subscriptions_url).with(query: hash_including({}))
                                         .to_return { |request| list_subscriptions(request) }
    stub_request(:post, subscriptions_url).to_return { |request| { body: add_trial(request).to_json } }
    allow(PosthogService).to receive(:capture)
  end

  def create_plan(slug, price_cents)
    SubscriptionPlan.create!(name: slug.titleize, slug: slug, price_per_user_cents: price_cents,
                             stripe_price_id: "price_#{slug}", active: true, features: [], limits: {})
  end

  def subscriptions_url
    "https://api.stripe.com/v1/subscriptions"
  end

  def sessions_url
    "https://api.stripe.com/v1/checkout/sessions"
  end

  def expire_url
    %r{\A#{Regexp.escape(sessions_url)}/[^/]+/expire\z}
  end

  def link_customer
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: free, status: :active,
                                  stripe_customer_id: "cus_1", user_count: 1, price_per_user_cents: 0)
  end

  def add_customer
    customers << { id: "cus_#{customers.size + 1}", object: "customer" }
    customers.last
  end

  def stripe_page(id, mode: "subscription", status: "open", customer: "cus_1")
    { id: id, object: "checkout.session", customer: customer, mode: mode, status: status,
      url: "https://checkout.stripe.test/#{id}" }
  end

  def add_page(request)
    fields = Rack::Utils.parse_nested_query(request.body)
    pages << stripe_page("cs_#{pages.size + 1}", mode: fields["mode"], customer: fields["customer"])
    pages.last
  end

  def list(url, data, has_more: false)
    { body: { object: "list", url: url, has_more: has_more, data: data }.to_json }
  end

  def list_pages(request)
    query = request.uri.query_values
    found = pages.select do |page|
      page[:customer] == query["customer"] && [nil, page[:status]].include?(query["status"])
    end
    after = found.index { |page| page[:id] == query["starting_after"] }
    found = found.drop(after + 1) if after
    list("/v1/checkout/sessions", found.first(list_size), has_more: found.size > list_size)
  end

  # Stripe expires an open session only.
  # https://docs.stripe.com/api/checkout/sessions/expire
  def expire_page(request)
    page = pages.find { |candidate| candidate[:id] == request.uri.path.split("/")[-2] }
    return stripe_error(400, "This Checkout Session is #{page[:status]}") unless page[:status] == "open"

    page[:status] = "expired"
    # A subscription still waiting on the page's payment ends with it.
    subscriptions.find { |sub| sub[:id] == page[:subscription] }&.store(:status, "incomplete_expired")
    { body: page.to_json }
  end

  def stripe_error(status, message)
    { status: status, body: { error: { type: "invalid_request_error", message: message } }.to_json }
  end

  # As Stripe does, leave canceled subscriptions out unless a status is asked for.
  def list_subscriptions(request)
    query = request.uri.query_values
    found = subscriptions.select do |sub|
      sub[:customer] == query["customer"] && (query.key?("status") || sub[:status] != "canceled")
    end
    list("/v1/subscriptions", found)
  end

  def add_subscription(status, customer: "cus_1")
    ends = 14.days.from_now.to_i
    subscriptions << { id: "sub_#{subscriptions.size + 1}", object: "subscription", customer: customer,
                       status: status, trial_end: ends, current_period_start: Time.current.to_i,
                       current_period_end: ends }
    subscriptions.last
  end

  def add_trial(request)
    add_subscription("trialing", customer: Rack::Utils.parse_nested_query(request.body)["customer"])
  end

  # The customer pays an open page.
  def pay(page)
    page[:status] = "complete"
    add_subscription("active", customer: page[:customer])
  end

  def open_pages
    pages.select { |page| page[:status] == "open" && page[:mode] == "subscription" }.pluck(:id)
  end

  def path(action)
    "/v1/workspaces/#{workspace.id}/billing/#{action}"
  end

  def request_billing(action)
    post path(action), params: { price_id: "price_team" }, headers: headers, as: :json
  end

  def expect_refusal(message)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body.dig("error", "code")).to eq("billing_error")
    expect(response.parsed_body.dig("error", "message")).to include(message)
  end

  describe "opening another Checkout page" do
    it "expires the first, so only one can be paid" do
      request_billing(:checkout)
      request_billing(:checkout)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "checkout_url")).to eq("https://checkout.stripe.test/cs_2")
      expect(open_pages).to eq(["cs_2"])
    end

    context "when Stripe lists the open pages over several requests" do
      let(:list_size) { 1 }

      it "expires every one" do
        link_customer
        pages.push(stripe_page("cs_a"), stripe_page("cs_b"), stripe_page("cs_c"))

        request_billing(:checkout)

        expect(open_pages).to eq(["cs_4"])
      end
    end

    it "leaves pages that add no subscription, and pages that are no longer open" do
      link_customer
      pages.push(stripe_page("cs_pay", mode: "payment"), stripe_page("cs_setup", mode: "setup"),
                 stripe_page("cs_done", status: "complete"), stripe_page("cs_old", status: "expired"))

      request_billing(:checkout)

      expect(response).to have_http_status(:ok)
      expect(pages.first(4).pluck(:status)).to eq(%w[open open complete expired])
      expect(a_request(:post, expire_url)).not_to have_been_made
    end
  end

  describe "starting a trial" do
    it "expires a page left open before the trial begins" do
      request_billing(:checkout)
      open_when_started = nil
      stub_request(:post, subscriptions_url).to_return do |request|
        open_when_started = open_pages
        { body: add_trial(request).to_json }
      end

      request_billing(:trial)

      expect(response).to have_http_status(:created)
      expect(open_when_started).to eq([])
      expect(pages.pluck(:status)).to eq(["expired"])
    end
  end

  # A payment waiting on 3-D Secure leaves its page open, and the page already
  # has a subscription, which is incomplete.
  describe "a trial after a payment was left unfinished" do
    before do
      link_customer
      pages << stripe_page("cs_3ds").merge(subscription: add_subscription("incomplete")[:id])
    end

    def expect_trial
      expect(response).to have_http_status(:created)
      expect(pages.pluck(:status)).to eq(["expired"])
      expect(subscriptions.pluck(:status)).to eq(%w[incomplete_expired trialing])
      expect(workspace.reload.workspace_subscription).to have_attributes(status: "trialing",
                                                                         stripe_subscription_id: "sub_2")
    end

    it "gives up that payment and starts" do
      request_billing(:trial)

      expect_trial
    end

    it "starts when a webhook has linked the record to that subscription" do
      workspace.workspace_subscription.update!(status: :incomplete, stripe_subscription_id: "sub_1")

      request_billing(:trial)

      expect_trial
    end

    it "leaves the page alone when the record is linked to a subscription that has run" do
      workspace.workspace_subscription.update!(status: :canceled, stripe_subscription_id: "sub_ran")

      request_billing(:trial)

      expect_refusal("already has or has had")
      expect(open_pages).to eq(["cs_3ds"])
    end
  end

  # Going on would leave a second page, or a trial, beside one that can be paid.
  %i[checkout trial].each do |action|
    describe "a #{action} when an earlier page cannot be dealt with" do
      before do
        link_customer
        pages << stripe_page("cs_stuck")
      end

      def expect_nothing_added
        expect_refusal("earlier checkout page")
        expect(pages.pluck(:id)).to eq(["cs_stuck"])
        expect(subscriptions).to be_empty
        expect(workspace.reload.workspace_subscription).to have_attributes(status: "active",
                                                                           stripe_subscription_id: nil)
        expect(PosthogService).not_to have_received(:capture)
      end

      it "is refused when Stripe will not expire it" do
        stub_request(:post, expire_url).to_return(stripe_error(500, "down"))

        request_billing(action)

        expect_nothing_added
      end

      it "is refused when Stripe cannot list the open pages" do
        stub_request(:get, sessions_url).with(query: hash_including({})).to_return(stripe_error(500, "down"))

        request_billing(action)

        expect_nothing_added
      end
    end
  end

  describe "a page paid while a request is under way" do
    before do
      link_customer
      pages << stripe_page("cs_paid")
    end

    # Subscriptions are asked about only once no page is left open to add one.
    { checkout: "billing portal", trial: "already has or has had" }.each do |action, message|
      it "refuses the #{action} when it is paid just before the open pages are listed" do
        stub_request(:get, sessions_url).with(query: hash_including({})).to_return do |request|
          pay(pages.first) if pages.first[:status] == "open"
          list_pages(request)
        end

        request_billing(action)

        expect_refusal(message)
        expect(pages.size).to eq(1)
        expect(subscriptions.size).to eq(1)
      end

      it "refuses the #{action}, and the next one, when it is paid as it is being expired" do
        stub_request(:post, expire_url).to_return do |request|
          pay(pages.first)
          expire_page(request)
        end

        request_billing(action)
        expect_refusal("earlier checkout page")

        request_billing(action)
        expect_refusal(message)
        expect(pages.size).to eq(1)
        expect(subscriptions.size).to eq(1)
      end
    end
  end

  # Two requests at once, such as two tabs, each on its own connection.
  # Truncation, because threads cannot see rows inside the suite's transaction.
  describe "requests at the same moment", :truncation do
    def request_in_thread(request_path, sent_headers)
      Thread.new do
        session = ActionDispatch::Integration::Session.new(Rails.application)
        session.post(request_path, params: { price_id: "price_team" }, headers: sent_headers, as: :json)
        session.response.status
      end
    end

    # Runs `first`, and while Stripe is still answering its POST to `url`, runs
    # `second`. Returns both HTTP statuses.
    def overlap(first, second, url:, &answer)
      paths = [path(first), path(second)]
      sent_headers = headers
      arrived = Queue.new
      held = false
      stub_request(:post, url).to_return do |request|
        unless held
          held = true
          arrived << true
          sleep 1
        end
        { body: answer.call(request).to_json }
      end

      one = request_in_thread(paths.first, sent_headers)
      expect(arrived.pop(timeout: 30)).to be(true), "the first request never reached Stripe"
      two = request_in_thread(paths.last, sent_headers)
      [one.value, two.value]
    end

    it "leaves one page open after two checkouts" do
      link_customer

      statuses = overlap(:checkout, :checkout, url: sessions_url) { |request| add_page(request) }

      expect(statuses).to eq([200, 200])
      expect(open_pages).to eq(["cs_2"])
    end

    it "leaves no page open when a trial is asked for during a checkout" do
      link_customer

      statuses = overlap(:checkout, :trial, url: sessions_url) { |request| add_page(request) }

      expect(statuses).to eq([200, 201])
      expect(open_pages).to eq([])
      expect(subscriptions.pluck(:status)).to eq(["trialing"])
    end

    it "refuses a checkout asked for while a trial is starting" do
      link_customer

      statuses = overlap(:trial, :checkout, url: subscriptions_url) { |request| add_trial(request) }

      expect(statuses).to eq([201, 422])
      expect(pages).to be_empty
    end

    # Pages are found by customer, so a second customer's would be missed.
    it "gives a workspace one Stripe customer when its first two checkouts overlap" do
      statuses = overlap(:checkout, :checkout, url: "https://api.stripe.com/v1/customers") { add_customer }

      expect(statuses).to eq([200, 200])
      expect(customers.size).to eq(1)
      expect(open_pages.size).to eq(1)
    end
  end
end
