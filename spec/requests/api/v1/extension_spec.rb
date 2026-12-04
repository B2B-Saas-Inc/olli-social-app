# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Chrome extension API" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:token) { member.extension_tokens.create!(workspace: workspace) }
  let(:headers) { { "X-Olli-Extension-Token" => token.raw_token, "Content-Type" => "application/json" } }
  let(:snapshot) do
    { type: "post_impressions", data: { linkedin_post_urn: "urn:li:activity:1", impression_count: 12 },
      collected_at: Time.current.iso8601, page_url: "https://www.linkedin.com/analytics/" }
  end

  it "lets an ordinary member create their own token" do
    post "/v1/workspaces/#{workspace.slug}/extension_token", headers: auth_headers_for(member)

    expect(response).to have_http_status(:created)
    expect(response.parsed_body.dig("data", "attributes", "token")).to be_present
  end

  it "stores snapshot data as sent" do
    post "/v1/extension/analytics", params: { snapshots: [snapshot] }.to_json, headers: headers

    expect(response).to have_http_status(:created)
    expect(ExtensionAnalyticsSnapshot.last.data).to eq("linkedin_post_urn" => "urn:li:activity:1", "impression_count" => 12)
  end

  it "rejects a bad batch whole, with a readable error" do
    post "/v1/extension/analytics", params: { snapshots: [snapshot, { type: "nope", data: { a: 1 } }] }.to_json,
                                    headers: headers

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.dig("error", "code")).to eq("VALIDATION_ERROR")
    expect(ExtensionAnalyticsSnapshot.count).to eq(0)
  end

  it "answers a missing batch with 422" do
    post "/v1/extension/analytics", params: {}.to_json, headers: headers

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "stops accepting the token of someone removed from the workspace" do
    token
    member.workspace_memberships.update_all(status: WorkspaceMembership.statuses[:inactive])

    get "/v1/extension/status", headers: headers

    expect(response).to have_http_status(:unauthorized)
  end

  it "filters snapshots by snapshot_type" do
    token.extension_analytics_snapshots.create!(user: member, workspace: workspace, snapshot_type: "profile_views",
                                                data: { count: 3 }, collected_at: Time.current)

    get "/v1/workspaces/#{workspace.slug}/extension_snapshots", params: { snapshot_type: "search_appearances" },
                                                                headers: auth_headers_for(member)

    expect(response.parsed_body["data"]).to eq([])
  end
end
