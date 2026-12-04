# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::VisitorSessions", type: :request do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:base_path) { "/v1/workspaces/#{workspace.id}/visitor_sessions" }

  # The attributes the web app reads (VisitorSession in src/types/api.ts).
  let(:web_attributes) do
    %w[visitor_id email company linkedin_url page_view_count first_seen_at last_seen_at
       enriched_at enriched referrer_source job_title enrichment_provider created_at]
  end

  def subscribe(target, slug)
    plan = SubscriptionPlan.find_or_create_by!(slug: slug) do |p|
      p.name = slug.titleize
      p.price_per_user_cents = 2900
      p.active = true
      p.features = []
      p.limits = {}
    end
    WorkspaceSubscription.create!(workspace: target, subscription_plan: plan, status: :active,
                                  user_count: 1, price_per_user_cents: 2900)
  end

  def create_visitor(attributes = {})
    defaults = { workspace: workspace, visitor_id: SecureRandom.uuid, first_seen_at: 2.days.ago,
                 last_seen_at: 1.hour.ago }
    VisitorSession.create!(defaults.merge(attributes))
  end

  before { subscribe(workspace, "team") }

  describe "GET /v1/workspaces/:workspace_id/visitor_sessions" do
    let!(:identified) do
      create_visitor(email: "ada@example.com", company: "Analytical Engines", job_title: "Engineer",
                     linkedin_url: "https://www.linkedin.com/in/ada", referrer_source: "linkedin",
                     page_view_count: 3, enriched_at: 1.hour.ago, enrichment_provider: "vector",
                     enrichment_data: { "ip" => "203.0.113.7" })
    end
    let!(:anonymous) { create_visitor(referrer_source: "direct", last_seen_at: 1.day.ago) }

    it "returns the sessions, most recently seen first" do
      get base_path, headers: headers

      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data.pluck("id")).to eq([identified.id, anonymous.id])
      expect(data.pluck("type").uniq).to eq(["visitor_session"])
      expect(data.first["attributes"]).to include(
        "visitor_id" => identified.visitor_id,
        "email" => "ada@example.com",
        "company" => "Analytical Engines",
        "job_title" => "Engineer",
        "linkedin_url" => "https://www.linkedin.com/in/ada",
        "referrer_source" => "linkedin",
        "page_view_count" => 3,
        "enriched" => true,
        "enrichment_provider" => "vector"
      )
      expect(data.last["attributes"]).to include("company" => nil, "email" => nil, "enriched" => false)
    end

    it "paginates the list" do
      get base_path, headers: headers

      expect(response.parsed_body["meta"]).to include("page" => 1, "total_count" => 2, "total_pages" => 1)
    end

    it "returns exactly the attributes the web app reads, with no IP address or raw enrichment data" do
      get base_path, headers: headers

      response.parsed_body["data"].each do |resource|
        expect(resource["attributes"].keys).to match_array(web_attributes)
      end
      expect(response.body).not_to include("203.0.113.7")
    end

    it "filters by source, company and enrichment" do
      [{ source: "linkedin" }, { company: "analytical" }, { enriched: "true" }].each do |filter|
        get base_path, params: filter, headers: headers
        expect(response.parsed_body["data"].pluck("id")).to eq([identified.id]), "filter #{filter}"
      end

      get base_path, params: { enriched: "false" }, headers: headers
      expect(response.parsed_body["data"].pluck("id")).to eq([anonymous.id])
    end

    it "leaves out sessions from other workspaces" do
      other = create_visitor(workspace: create(:workspace))

      get base_path, headers: headers

      expect(response.parsed_body["data"].pluck("id")).not_to include(other.id)
    end

    it "requires a plan with pixel tracking" do
      workspace.workspace_subscription.destroy!

      get base_path, headers: headers

      expect(response).to have_http_status(:payment_required)
    end
  end

  describe "GET /v1/workspaces/:workspace_id/visitor_sessions/:id" do
    let(:session) { create_visitor(company: "Analytical Engines", referrer_source: "google") }

    it "returns the session to a workspace member without the IP address from its page views" do
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :active)
      PageView.create!(workspace: workspace, pixel_id: "px_test", visitor_id: session.visitor_id,
                       url: "https://example.com/pricing", ip_address: "198.51.100.0", user_agent: "RSpec")

      get "#{base_path}/#{session.id}", headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data).to include("id" => session.id, "type" => "visitor_session")
      expect(data["attributes"].keys).to match_array(web_attributes)
      expect(data["attributes"]).to include("company" => "Analytical Engines", "referrer_source" => "google")
      expect(response.body).not_to include("198.51.100.0")
    end

    it "returns 404 for another workspace's session" do
      other = create_visitor(workspace: create(:workspace))

      get "#{base_path}/#{other.id}", headers: headers

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST /v1/workspaces/:workspace_id/visitor_sessions/:id/enrich" do
    it "queues enrichment, which the job can then run" do
      session = create_visitor(company: "Analytical Engines")

      post "#{base_path}/#{session.id}/enrich", headers: headers

      expect(response).to have_http_status(:ok)
      expect(EnrichVisitorJob).to have_been_enqueued.with(session.id)
      expect { perform_enqueued_jobs }.to change { session.reload.enriched? }.to(true)
    end
  end
end
