# frozen_string_literal: true

require "rails_helper"

# Interface preferences are kept per person and per workspace (spec 4.2, 4.3,
# 11.9), so the sidebar and side columns look the same on every device.
RSpec.describe "My interface preferences", type: :request do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/me/preferences" }

  def attributes
    response.parsed_body.dig("data", "attributes")
  end

  it "starts with the sidebar open and every side column shown" do
    get path, headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    expect(attributes).to eq("sidebar_collapsed" => false, "side_column_hidden" => {})
  end

  it "saves a change and reads it back, as another device would" do
    patch path, params: { preferences: { sidebar_collapsed: true, side_column_hidden: { feed: true } } },
                headers: auth_headers_for(member), as: :json
    expect(response).to have_http_status(:ok)

    get path, headers: auth_headers_for(member)
    expect(attributes).to eq("sidebar_collapsed" => true, "side_column_hidden" => { "feed" => true })
  end

  it "changes only the keys it is sent" do
    patch path, params: { side_column_hidden: { feed: true } }, headers: auth_headers_for(member), as: :json
    patch path, params: { side_column_hidden: { compose: true } }, headers: auth_headers_for(member), as: :json
    patch path, params: { sidebar_collapsed: true }, headers: auth_headers_for(member), as: :json

    expect(attributes).to eq("sidebar_collapsed" => true, "side_column_hidden" => { "feed" => true, "compose" => true })
  end

  it "ignores pages that have no side column" do
    patch path, params: { side_column_hidden: { billing: true, goals: true } }, headers: auth_headers_for(member), as: :json

    expect(attributes["side_column_hidden"]).to eq("goals" => true)
  end

  it "keeps one person's choice from another's" do
    other = member_of(workspace)
    patch path, params: { sidebar_collapsed: true }, headers: auth_headers_for(member), as: :json

    get path, headers: auth_headers_for(other)
    expect(attributes["sidebar_collapsed"]).to be(false)
  end

  it "keeps a choice to one workspace" do
    elsewhere = create(:workspace)
    create(:workspace_membership, user: member, workspace: elsewhere, role: :member, status: :active)
    patch path, params: { sidebar_collapsed: true }, headers: auth_headers_for(member), as: :json

    get "/v1/workspaces/#{elsewhere.slug}/me/preferences", headers: auth_headers_for(member)
    expect(attributes["sidebar_collapsed"]).to be(false)
  end

  it "refuses someone outside the workspace" do
    get path, headers: auth_headers_for(create(:user))

    expect(response.status).to be_in([403, 404])
  end
end
