# frozen_string_literal: true

require "rails_helper"

# Runs the real Linkedin::PostService, so the controller has to call it the way
# it is defined.
RSpec.describe "LinkedIn company page analytics", type: :request do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/integrations/linkedin/analytics" }

  def connect(user, token:, organization_id: nil)
    settings = organization_id ? { "selected_organization_id" => organization_id } : {}
    create(:integration, workspace: workspace, user: user, access_token: token, platform_settings: settings)
  end

  def stub_statistics(organization_id, token:, impressions: 120)
    stub_request(:get, "https://api.linkedin.com/rest/organizationalEntityShareStatistics")
      .with(query: { q: "organizationalEntity", organizationalEntity: "urn:li:organization:#{organization_id}" },
            headers: { "Authorization" => "Bearer #{token}" })
      .to_return(body: { elements: [{ totalShareStatistics: { impressionCount: impressions } }] }.to_json)
  end

  def fetch(params = {})
    get path, params: params, headers: auth_headers_for(member)
  end

  # olli-social-mcp's get_linkedin_analytics sends no parameters.
  it "reports the workspace's selected company page when none is named" do
    connect(member, token: "own")
    connect(workspace.owner, token: "page", organization_id: "42")
    statistics = stub_statistics("42", token: "page")

    fetch

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig("data", "total_impressions")).to eq(120)
    expect(statistics).to have_been_requested
  end

  it "reports a named company page through the caller's own connection" do
    connect(member, token: "own")
    connect(workspace.owner, token: "page", organization_id: "42")
    statistics = stub_statistics("77", token: "own", impressions: 5)

    fetch(organization_id: "77")

    expect(response.parsed_body.dig("data", "total_impressions")).to eq(5)
    expect(statistics).to have_been_requested
  end

  it "returns lifetime totals when a date range is sent" do
    connect(member, token: "own", organization_id: "42")
    stub_statistics("42", token: "own")

    fetch(start_date: "2026-11-01", end_date: "2026-11-30")

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig("data", "total_impressions")).to eq(120)
  end

  it "returns no figures when no company page is selected" do
    connect(member, token: "own")

    fetch

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["data"]).to eq({})
  end
end
