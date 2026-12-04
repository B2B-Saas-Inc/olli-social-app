# frozen_string_literal: true

require "rails_helper"

# A workspace with a lapsed subscription is refused. The check reads
# current_workspace, so it must run after set_current_workspace.
RSpec.describe "Subscription enforcement", type: :request do
  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:refusal) do
    { "error" => "Active subscription required", "code" => "subscription_required", "upgrade_url" => "/billing" }
  end

  def subscribe(workspace, **attributes)
    plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
      p.name = "Team"
      p.price_per_user_cents = 2900
      p.active = true
      p.features = []
      p.limits = {}
    end
    WorkspaceSubscription.create!({ workspace: workspace, subscription_plan: plan, status: :active,
                                    user_count: 1, price_per_user_cents: 2900 }.merge(attributes))
  end

  lapsed = {
    "canceled" => { status: :canceled },
    "unpaid" => { status: :unpaid },
    "incomplete" => { status: :incomplete },
    "trialing past its end date" => { status: :trialing, trial_ends_at: 1.day.ago },
    "trialing with no end date" => { status: :trialing, trial_ends_at: nil }
  }

  lapsed.each do |state, attributes|
    context "when the subscription is #{state}" do
      before { subscribe(workspace, **attributes) }

      it "refuses a signed-in member" do
        get "/v1/workspaces/#{workspace.id}/campaigns", headers: headers

        expect(response).to have_http_status(:payment_required)
        expect(response.parsed_body).to eq(refusal)
      end

      it "refuses an API key" do
        token = ApiKey.generate_for(user, name: "MCP").fetch(:token)

        get "/v1/workspaces/#{workspace.id}/campaigns", headers: { "X-API-Key" => token }

        expect(response).to have_http_status(:payment_required)
        expect(response.parsed_body).to eq(refusal)
      end
    end
  end

  current = {
    "active" => { status: :active },
    "past due while Stripe retries the payment" => { status: :past_due },
    "trialing before its end date" => { status: :trialing, trial_ends_at: 1.day.from_now },
    "canceled under a manual override" => { status: :canceled, manual_override: true }
  }

  current.each do |state, attributes|
    it "allows a workspace that is #{state}" do
      subscribe(workspace, **attributes)

      get "/v1/workspaces/#{workspace.id}/campaigns", headers: headers

      expect(response).to have_http_status(:ok)
    end
  end

  it "allows a workspace with no subscription record" do
    get "/v1/workspaces/#{workspace.id}/campaigns", headers: headers

    expect(response).to have_http_status(:ok)
  end

  # Past due is let through everywhere access depends on the subscription, not
  # only by the enforcement check.
  context "when the subscription is past due" do
    before { subscribe(workspace, status: :past_due) }

    it "lets an admin create a campaign" do
      post "/v1/workspaces/#{workspace.id}/campaigns",
           params: { campaign: { title: "Launch", purpose: "awareness" } }, headers: headers, as: :json

      expect(response).to have_http_status(:created)
    end

    it "lets an admin create an API key" do
      workspace

      post "/v1/profile/api_keys", params: { name: "MCP" }, headers: headers, as: :json

      expect(response).to have_http_status(:created)
    end

    it "keeps the paid modules on while PostHog is unreachable" do
      allow(FeatureFlagService).to receive(:evaluate).and_raise(StandardError, "PostHog is down")

      get "/v1/workspaces/#{workspace.id}/plan_features", headers: headers

      expect(response.parsed_body.dig("data", "flags", "analytics")).to be(true)
    end
  end

  context "when the subscription is canceled" do
    before { subscribe(workspace, status: :canceled) }

    it "refuses a workspace addressed by slug" do
      get "/v1/workspaces/#{workspace.slug}/campaigns", headers: headers

      expect(response).to have_http_status(:payment_required)
    end

    it "refuses a write before the action runs" do
      expect do
        post "/v1/workspaces/#{workspace.id}/campaigns",
             params: { campaign: { title: "Launch", purpose: "awareness" } }, headers: headers, as: :json
      end.not_to change(Campaign, :count)

      expect(response).to have_http_status(:payment_required)
    end

    # One endpoint from each of the other controller families.
    %w[notifications drafts ai/usage ai/avatar/conversations visitor_sessions integrations].each do |path|
      it "refuses GET #{path}" do
        get "/v1/workspaces/#{workspace.id}/#{path}", headers: headers

        expect(response).to have_http_status(:payment_required)
        expect(response.parsed_body["code"]).to eq("subscription_required")
      end
    end

    # The member list is exempt for the web app, which reads it to learn the
    # signed-in person's role. Reading or changing one membership is not.
    it "refuses to show, change or remove a membership" do
      membership = create(:workspace_membership, workspace: workspace)
      path = "/v1/workspaces/#{workspace.id}/memberships/#{membership.id}"

      get path, headers: headers
      expect(response).to have_http_status(:payment_required)

      patch path, params: { membership: { role: "admin" } }, headers: headers, as: :json
      expect(response).to have_http_status(:payment_required)
      expect(membership.reload).to be_role_member

      delete path, headers: headers
      expect(response).to have_http_status(:payment_required)
      expect(WorkspaceMembership.exists?(membership.id)).to be(true)
    end

    it "lets a member read and answer replies on a support ticket" do
      ticket = workspace.support_tickets.create!(user: user, subject: "Cannot pay")
      ticket.support_ticket_messages.create!(user: create(:user), body: "How can we help?")
      path = "/v1/workspaces/#{workspace.id}/support_tickets/#{ticket.id}/messages"

      get path, headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"].map { |m| m.dig("attributes", "body") }).to eq(["How can we help?"])

      post path, params: { body: "My card was declined." }, headers: headers, as: :json
      expect(response).to have_http_status(:created)
      expect(ticket.support_ticket_messages.count).to eq(2)
    end

    # These stay open so that a lapsed workspace can pay, see its plan, tell who
    # its admins are and ask for help.
    %w[billing billing/invoices plan_features onboarding support_tickets memberships].each do |path|
      it "still answers GET #{path}" do
        allow(FeatureFlagService).to receive(:flags_for).and_return({}) # no PostHog in tests

        get "/v1/workspaces/#{workspace.id}/#{path}", headers: headers

        expect(response).to have_http_status(:ok)
      end
    end

    # The workspace's own routes stay open to a signed-in user too: see
    # workspace_member_routes_spec.rb.
    it "still answers routes that name no workspace, and the workspace itself" do
      %w[/v1/profile /v1/workspaces /v1/profile/api_keys].push("/v1/workspaces/#{workspace.id}").each do |path|
        get path, headers: headers

        expect(response).to have_http_status(:ok), "#{path} answered #{response.status}"
      end
    end

    it "tells someone outside the workspace nothing about it" do
      %w[campaigns memberships].each do |path|
        get "/v1/workspaces/#{workspace.id}/#{path}", headers: auth_headers_for(create(:user))

        expect(response).to have_http_status(:not_found), "#{path} answered #{response.status}"
      end
    end
  end

  describe "callback order" do
    it "loads the workspace before checking its subscription in every API controller" do
      Rails.application.eager_load!

      misordered = Api::V1::BaseController.descendants.select do |controller|
        filters = controller._process_action_callbacks.select { |callback| callback.kind == :before }.map(&:filter)
        load_at = filters.index(:set_current_workspace)
        check_at = filters.index(:enforce_active_subscription)
        load_at && check_at && load_at > check_at
      end

      expect(misordered.map(&:name)).to be_empty
    end
  end
end
