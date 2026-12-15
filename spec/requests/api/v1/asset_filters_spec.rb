# frozen_string_literal: true

require "rails_helper"

# The web and mobile apps send asset_type and search; the MCP server sends type
# and q. Both pairs filter the library.
RSpec.describe "Asset filters", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:path) { "/v1/workspaces/#{workspace.id}/assets" }

  before do
    { "Launch video" => "video", "Launch quote" => "quote", "Pricing sheet" => "document" }.each do |name, type|
      workspace.assets.create!(name: name, asset_type: type, uploaded_by_id: user.id)
    end
  end

  def listed(params)
    get path, params: params, headers: auth_headers_for(user)

    expect(response).to have_http_status(:ok)
    response.parsed_body["data"].map { |asset| asset.dig("attributes", "name") }
  end

  %i[type asset_type].each do |param|
    it "filters by #{param}" do
      expect(listed(param => "video")).to eq(["Launch video"])
    end
  end

  %i[q search].each do |param|
    it "searches names by #{param}" do
      expect(listed(param => "launch")).to contain_exactly("Launch video", "Launch quote")
    end
  end

  it "takes several types as a comma list" do
    expect(listed(asset_type: "video,document")).to contain_exactly("Launch video", "Pricing sheet")
  end

  it "applies a type and a search together" do
    expect(listed(asset_type: "quote", search: "launch")).to eq(["Launch quote"])
  end

  it "counts only the matching assets" do
    listed(search: "pricing")

    expect(response.parsed_body.dig("meta", "total_count")).to eq(1)
  end

  it "uses type and q when both names are sent" do
    expect(listed(type: "video", asset_type: "quote", q: "launch", search: "pricing")).to eq(["Launch video"])
  end

  it "skips a blank param for the other name" do
    expect(listed(type: "", asset_type: "video", q: "", search: "launch")).to eq(["Launch video"])
  end

  it "ignores a filter that is not text" do
    expect(listed(search: ["launch"], asset_type: { name: "video" }).size).to eq(3)
  end
end
