# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Short link domains", :short_links do
  let(:workspace) { create(:workspace) }
  let(:admin) { member_of(workspace, role: :admin) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/short_link_domains" }

  it "asks a Free workspace to upgrade" do
    post path, headers: auth_headers_for(admin), as: :json, params: { hostname: "go.brand.com" }

    expect(response).to have_http_status(:payment_required)
    expect(response.parsed_body["error"]).to include("code" => "plan_limit", "message" => ShortLinks::DomainAccess::MESSAGE)
  end

  it "asks a Free workspace for a Link in bio domain to upgrade, in its own words" do
    post path, headers: auth_headers_for(admin), as: :json, params: { hostname: "bio.brand.com", purpose: "bio_page" }

    expect(response).to have_http_status(:payment_required)
    expect(response.parsed_body.dig("error", "message")).to eq(BioPages::Access::DOMAIN_MESSAGE)
  end

  context "with the Team plan" do
    before { put_on_plan(workspace, "team") }

    it "adds a domain and gives the DNS records to set" do
      post path, headers: auth_headers_for(admin), as: :json, params: { hostname: "https://Go.Brand.com/" }

      expect(response).to have_http_status(:created)
      data = response.parsed_body["data"]
      expect(data).to include("hostname" => "go.brand.com", "status" => "pending_dns")
      expect(data["records"]).to contain_exactly(
        { "type" => "CNAME", "name" => "go.brand.com", "value" => "olli-social-api.fly.dev" },
        hash_including("type" => "TXT", "name" => "_olli-verify.go.brand.com")
      )
    end

    it "keeps short-link domains and Link in bio domains in separate lists", :aggregate_failures do
      post path, headers: auth_headers_for(admin), as: :json, params: { hostname: "go.brand.com" }
      post path, headers: auth_headers_for(admin), as: :json, params: { hostname: "bio.brand.com", purpose: "bio_page" }
      expect(response.parsed_body["data"]).to include("purpose" => "bio_page")

      get path, headers: auth_headers_for(admin)
      expect(response.parsed_body["data"].pluck("hostname")).to eq(["go.brand.com"])

      get path, headers: auth_headers_for(admin), params: { purpose: "bio_page" }
      expect(response.parsed_body["data"].pluck("hostname")).to eq(["bio.brand.com"])
    end

    it "never offers a Link in bio domain for short links", :aggregate_failures do
      domain = create(:short_link_domain, workspace: workspace, hostname: "bio.brand.com", status: :active, purpose: :bio_page)

      patch "/v1/workspaces/#{workspace.slug}/short_link_settings", headers: auth_headers_for(admin), as: :json, params: { domain_id: domain.id }
      expect(response).to have_http_status(:bad_request)
      expect(ShortLinks::Settings.new(workspace).domain).to be_nil
    end

    it "refuses an apex domain and Olli's own hosts", :aggregate_failures do
      post path, headers: auth_headers_for(admin), as: :json, params: { hostname: "brand.com" }
      expect(response).to have_http_status(:unprocessable_content)

      post path, headers: auth_headers_for(admin), as: :json, params: { hostname: "x.olli.link" }
      expect(response.parsed_body.dig("error", "message")).to include("belongs to Olli")
    end

    it "keeps a removed domain serving the links posts already have" do
      domain = create(:short_link_domain, workspace: workspace, hostname: "go.brand.com", status: :active)
      create(:short_link, workspace: workspace, short_link_domain: domain, host: "go.brand.com")
      workspace.update!(settings: { "short_links" => { "domain_id" => domain.id } })

      delete "#{path}/#{domain.id}", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:no_content)
      expect(domain.reload).to be_status_retired
      expect(workspace.reload.settings.dig("short_links", "domain_id")).to be_nil
    end

    it "deletes an unused domain and its certificate" do
      domain = create(:short_link_domain, workspace: workspace, hostname: "go.brand.com", status: :active)
      ENV["FLY_API_TOKEN"] = "fly-token"
      removal = stub_request(:delete, "https://api.machines.dev/v1/apps/olli-social-api/certificates/go.brand.com").to_return(status: 204)

      delete "#{path}/#{domain.id}", headers: auth_headers_for(admin)

      expect(removal).to have_been_requested
      expect(ShortLinkDomain.exists?(domain.id)).to be(false)
    ensure
      ENV.delete("FLY_API_TOKEN")
    end

    it "is for admins only" do
      get path, headers: auth_headers_for(member_of(workspace))

      expect(response).to have_http_status(:forbidden)
    end
  end
end
