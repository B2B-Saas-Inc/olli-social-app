# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::VisitorSessions", type: :request do
  include_context "with every module on"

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

    it "honours per_page" do
      get base_path, params: { per_page: 1, page: 2 }, headers: headers

      expect(response.parsed_body["data"].pluck("id")).to eq([anonymous.id])
      expect(response.parsed_body["meta"]).to include("page" => 2, "per_page" => 1, "total_pages" => 2)
    end

    it "caps per_page at 100" do
      get base_path, params: { per_page: 5000 }, headers: headers

      expect(response.parsed_body["meta"]).to include("per_page" => 100)
    end

    it "uses the default page size when per_page is not a positive number" do
      ["0", "-5", "all", ["10"]].each do |per_page|
        get base_path, params: { per_page: per_page }, headers: headers

        expect(response).to have_http_status(:ok), "per_page #{per_page.inspect}"
        expect(response.parsed_body["meta"]).to include("per_page" => 25)
      end
    end

    it "searches email, company and visitor ID, ignoring case" do
      ["ADA@example", "analytical", identified.visitor_id[0, 13].upcase, "  Engines "].each do |term|
        get base_path, params: { search: term }, headers: headers

        expect(response.parsed_body["data"].pluck("id")).to eq([identified.id]), "search #{term.inspect}"
        expect(response.parsed_body["meta"]).to include("total_count" => 1)
      end
    end

    it "treats SQL wildcards in a search as plain text" do
      ["%", "_"].each do |term|
        get base_path, params: { search: term }, headers: headers

        expect(response.parsed_body["data"]).to be_empty, "search #{term.inspect}"
      end
    end

    it "ignores a blank search" do
      get base_path, params: { search: "   " }, headers: headers

      expect(response.parsed_body["data"].size).to eq(2)
    end

    it "combines a search with the other filters" do
      get base_path, params: { search: "analytical", source: "direct" }, headers: headers

      expect(response.parsed_body["data"]).to be_empty
    end

    it "does not search other workspaces" do
      create_visitor(workspace: create(:workspace), company: "Difference Engines")

      get base_path, params: { search: "engines" }, headers: headers

      expect(response.parsed_body["data"].pluck("id")).to eq([identified.id])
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

    def create_page_view(attributes = {})
      defaults = { workspace: workspace, visitor_id: session.visitor_id, pixel_id: "px_test",
                   url: "https://example.com/", ip_address: "198.51.100.0", user_agent: "RSpec Browser" }
      PageView.create!(defaults.merge(attributes))
    end

    it "returns the session to a workspace member" do
      member = create(:user)
      create(:workspace_membership, user: member, workspace: workspace, role: :member, status: :active)

      get "#{base_path}/#{session.id}", headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data).to include("id" => session.id, "type" => "visitor_session")
      expect(data["attributes"].keys).to match_array(web_attributes + ["recent_page_views"])
      expect(data["attributes"]).to include("company" => "Analytical Engines", "referrer_source" => "google",
                                            "recent_page_views" => [])
    end

    it "returns the visitor's page views, newest first" do
      create_page_view(url: "https://example.com/blog", created_at: 2.days.ago)
      create_page_view(url: "https://example.com/pricing", referrer: "https://www.google.com/",
                       referrer_source: "google", created_at: Time.zone.parse("2030-01-02T03:04:05Z"))

      get "#{base_path}/#{session.id}", headers: headers

      views = response.parsed_body.dig("data", "attributes", "recent_page_views")
      expect(views.pluck("url")).to eq(["https://example.com/pricing", "https://example.com/blog"])
      expect(views.first).to eq(
        "url" => "https://example.com/pricing",
        "referrer" => "https://www.google.com/",
        "referrer_source" => "google",
        "visited_at" => "2030-01-02T03:04:05.000Z"
      )
      expect(views.last).to include("referrer" => nil, "referrer_source" => nil)
    end

    it "leaves the IP address and user agent out" do
      create_page_view

      get "#{base_path}/#{session.id}", headers: headers

      expect(response.body).not_to include("198.51.100.0")
      expect(response.body).not_to include("RSpec Browser")
    end

    it "returns only this visitor's page views from this workspace" do
      create_page_view(url: "https://example.com/mine")
      create_page_view(url: "https://example.com/someone-else", visitor_id: SecureRandom.uuid)
      # Visitor IDs come from the browser, so two workspaces can hold the same one.
      create_page_view(url: "https://other.example/theirs", workspace: create(:workspace))

      get "#{base_path}/#{session.id}", headers: headers

      views = response.parsed_body.dig("data", "attributes", "recent_page_views")
      expect(views.pluck("url")).to eq(["https://example.com/mine"])
    end

    it "returns the 50 most recent page views" do
      51.times { |n| create_page_view(url: "https://example.com/#{n}", created_at: (100 - n).minutes.ago) }

      get "#{base_path}/#{session.id}", headers: headers

      views = response.parsed_body.dig("data", "attributes", "recent_page_views")
      expect(views.size).to eq(50)
      expect(views.first["url"]).to eq("https://example.com/50")
      expect(views.pluck("url")).not_to include("https://example.com/0")
    end

    it "returns 404 for another workspace's session" do
      other = create_visitor(workspace: create(:workspace))

      get "#{base_path}/#{other.id}", headers: headers

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /v1/workspaces/:workspace_id/visitor_sessions/stats" do
    # VisitorStats in src/types/api.ts; the web app reads these from the top level of the body.
    it "returns the counts the Prospecting cards read" do
      create_visitor(referrer_source: "linkedin", enriched_at: 1.hour.ago)
      create_visitor(referrer_source: "linkedin")
      create_visitor(referrer_source: "twitter")
      create_visitor(referrer_source: "google", enriched_at: 1.hour.ago)
      create_visitor(referrer_source: "direct")
      # Created by identify before any page view, so it has no source yet.
      create_visitor(referrer_source: nil)
      create_visitor(workspace: create(:workspace), referrer_source: "facebook", enriched_at: 1.hour.ago)

      get "#{base_path}/stats", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(
        "total_visitors" => 6,
        "social_visitors" => 3,
        "enriched_count" => 2,
        "by_source" => { "linkedin" => 2, "twitter" => 1, "google" => 1, "direct" => 1 }
      )
    end

    it "returns zeros for a workspace without visitors" do
      get "#{base_path}/stats", headers: headers

      expect(response.parsed_body).to eq(
        "total_visitors" => 0, "social_visitors" => 0, "enriched_count" => 0, "by_source" => {}
      )
    end

    it "requires a plan with pixel tracking" do
      workspace.workspace_subscription.destroy!

      get "#{base_path}/stats", headers: headers

      expect(response).to have_http_status(:payment_required)
    end
  end

  describe "the since parameter on the list and stats" do
    # Seen once, before the cut-off.
    let!(:lapsed) do
      create_visitor(referrer_source: "linkedin", enriched_at: Time.zone.parse("2026-03-10T00:00:00Z"),
                     first_seen_at: Time.zone.parse("2026-02-01T00:00:00Z"),
                     last_seen_at: Time.zone.parse("2026-02-28T23:59:59Z"))
    end
    let!(:on_the_cut_off) do
      create_visitor(referrer_source: "google", company: "Analytical Engines",
                     first_seen_at: Time.zone.parse("2026-03-01T00:00:00Z"),
                     last_seen_at: Time.zone.parse("2026-03-01T00:00:00Z"))
    end
    # First seen before the cut-off and back after it.
    let!(:returning) do
      create_visitor(referrer_source: "twitter", enriched_at: Time.zone.parse("2026-02-02T00:00:00Z"),
                     first_seen_at: Time.zone.parse("2026-01-10T00:00:00Z"),
                     last_seen_at: Time.zone.parse("2026-03-15T12:00:00Z"))
    end

    let(:invalid_since) do
      [
        "yesterday", "03/01/2026", "1772323200", "2026-03", "26-03-01", "2026-13-01", "2026-02-30",
        "2026-02-30T10:00:00Z", "2026-03-01T99:00:00Z", "2026-03-01T", "2026-03-01junk",
        "999999-01-01", "-4800-01-01", "2026-03-01T#{"0" * 200}",
        # A "+" left unencoded in a query string arrives as a space, so the offset can't be trusted.
        "2026-03-01T00:00:00 02:00",
        ["2026-03-01"], { "from" => "2026-03-01" }
      ]
    end

    def listed_ids(params)
      get base_path, params: params, headers: headers

      expect(response).to have_http_status(:ok), "params #{params.inspect}: #{response.body}"
      response.parsed_body["data"].pluck("id")
    end

    it "lists the sessions last seen on or after a date, counting from midnight UTC" do
      expect(listed_ids(since: "2026-03-01")).to eq([returning.id, on_the_cut_off.id])
      expect(response.parsed_body["meta"]).to include("total_count" => 2)
    end

    it "accepts a time, with or without a UTC offset" do
      ["2026-03-01T00:00:00Z", "2026-03-01T02:00:00+02:00", "2026-02-28T19:00:00-05:00",
       "2026-03-01T00:00:00.000Z", "2026-03-01T00:00"].each do |since|
        expect(listed_ids(since: since)).to eq([returning.id, on_the_cut_off.id]), "since #{since}"
      end

      expect(listed_ids(since: "2026-03-01T00:00:01Z")).to eq([returning.id])
    end

    it "lists every session when since is absent or blank" do
      [{}, { since: "" }, { since: "  " }].each do |params|
        expect(listed_ids(params)).to eq([returning.id, on_the_cut_off.id, lapsed.id]), "params #{params}"
      end
    end

    it "combines since with the other filters and pagination" do
      expect(listed_ids(since: "2026-03-01", search: "analytical")).to eq([on_the_cut_off.id])
      expect(listed_ids(since: "2026-03-01", enriched: "true")).to eq([returning.id])
      expect(listed_ids(since: "2026-03-01", per_page: 1, page: 2)).to eq([on_the_cut_off.id])
    end

    it "does not list other workspaces' sessions" do
      create_visitor(workspace: create(:workspace), last_seen_at: Time.zone.parse("2026-03-20T00:00:00Z"))

      expect(listed_ids(since: "2026-03-01")).to eq([returning.id, on_the_cut_off.id])
    end

    it "limits every stats count to the sessions last seen since then" do
      get "#{base_path}/stats", params: { since: "2026-03-01" }, headers: headers

      expect(response.parsed_body).to eq(
        "total_visitors" => 2,
        "social_visitors" => 1,
        "enriched_count" => 1,
        "by_source" => { "google" => 1, "twitter" => 1 }
      )
    end

    it "counts every session in the stats when since is absent" do
      get "#{base_path}/stats", headers: headers

      expect(response.parsed_body).to include("total_visitors" => 3, "social_visitors" => 2, "enriched_count" => 2)
    end

    ["", "/stats"].each do |suffix|
      it "answers 400 for a since it cannot read on GET visitor_sessions#{suffix}" do
        invalid_since.each do |since|
          get "#{base_path}#{suffix}", params: { since: since }, headers: headers

          expect(response).to have_http_status(:bad_request), "since #{since.inspect}: #{response.status}"
          expect(response.parsed_body["error"]).to include("code" => "BAD_REQUEST", "message" => /since/)
        end
      end
    end
  end

  describe "POST /v1/workspaces/:workspace_id/visitor_sessions/:id/enrich" do
    # No provider is connected. Enrich used to mark the visitor enriched with
    # the data it already had, so the table reported a success that never happened.
    it "says enrichment is unavailable and leaves the visitor unenriched" do
      session = create_visitor(company: "Analytical Engines")

      post "#{base_path}/#{session.id}/enrich", headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"])
        .to include("code" => "ENRICHMENT_UNAVAILABLE", "message" => /no data provider/)
      expect(enqueued_jobs).to be_empty
      expect(session.reload).not_to be_enriched
    end

    it "still refuses members who are not workspace admins" do
      member = create(:user)
      create(:workspace_membership, workspace: workspace, user: member, role: :member)
      session = create_visitor

      post "#{base_path}/#{session.id}/enrich", headers: auth_headers_for(member)

      expect(response).to have_http_status(:forbidden)
    end
  end
end
