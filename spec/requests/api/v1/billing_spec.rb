# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Billing API", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:plan) { create(:subscription_plan, :free) }
  let!(:subscription) do
    create(:workspace_subscription,
      workspace: workspace,
      subscription_plan: plan,
      status: :active)
  end
  let(:headers) { auth_headers_for(user) }

  before do
    allow(PosthogService).to receive(:identify)
    allow(PosthogService).to receive(:capture)
  end

  describe "GET /v1/workspaces/:workspace_id/billing" do
    it "returns billing information" do
      get "/v1/workspaces/#{workspace.slug}/billing", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"]["subscription_status"]).to eq("active")
    end

    it "requires authentication" do
      get "/v1/workspaces/#{workspace.slug}/billing", as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /v1/workspaces/:workspace_id/billing/checkout" do
    let(:team_plan) { create(:subscription_plan, :team) }

    it "creates a Stripe checkout session for a valid plan" do
      mock_session = double("Stripe::Checkout::Session", url: "https://checkout.stripe.com/test")
      service = instance_double(StripeIntegration::BillingService)
      allow(StripeIntegration::BillingService).to receive(:new).and_return(service)
      allow(service).to receive(:create_checkout_session).and_return(mock_session)

      post "/v1/workspaces/#{workspace.slug}/billing/checkout", params: {
        price_id: team_plan.stripe_price_id
      }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"]["checkout_url"]).to eq("https://checkout.stripe.com/test")
    end

    it "rejects invalid price_id" do
      post "/v1/workspaces/#{workspace.slug}/billing/checkout", params: {
        price_id: "price_nonexistent"
      }, headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "requires admin role" do
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :active)

      post "/v1/workspaces/#{workspace.slug}/billing/checkout", params: {
        price_id: team_plan.stripe_price_id
      }, headers: auth_headers_for(member), as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "POST /v1/workspaces/:workspace_id/billing/trial" do
    let(:team_plan) { create(:subscription_plan, :team) }

    it "starts a trial subscription" do
      mock_subscription = double("WorkspaceSubscription", trial_ends_at: 14.days.from_now)
      service = instance_double(StripeIntegration::BillingService)
      allow(StripeIntegration::BillingService).to receive(:new).and_return(service)
      allow(service).to receive(:start_trial).and_return(mock_subscription)

      post "/v1/workspaces/#{workspace.slug}/billing/trial", params: {
        price_id: team_plan.stripe_price_id
      }, headers: headers, as: :json

      expect(response).to have_http_status(:created)
    end

    it "returns error when trial fails" do
      service = instance_double(StripeIntegration::BillingService)
      allow(StripeIntegration::BillingService).to receive(:new).and_return(service)
      allow(service).to receive(:start_trial).and_raise(
        StripeIntegration::BillingService::BillingError.new("Already has subscription")
      )

      post "/v1/workspaces/#{workspace.slug}/billing/trial", params: {
        price_id: team_plan.stripe_price_id
      }, headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      body = JSON.parse(response.body)
      expect(body["error"]["code"]).to eq("billing_error")
    end
  end
end
