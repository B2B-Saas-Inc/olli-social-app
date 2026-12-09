# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Mentions", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:headers) { auth_headers_for(workspace.owner) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/mentions" }

  it "saves a LinkedIn person pasted by URN and returns them by id" do
    post base, params: { key: "linkedin", profile: "urn:li:person:abc", name: "Sam Lee" }, headers: headers, as: :json

    expect(response).to have_http_status(:created)
    saved = response.parsed_body["data"]
    expect(saved).to include("name" => "Sam Lee", "identities" => { "linkedin_urn" => "urn:li:person:abc", "linkedin_name" => "Sam Lee" })

    get base, params: { ids: saved["id"] }, headers: headers
    expect(response.parsed_body["data"].pluck("id")).to eq([saved["id"]])
  end

  it "explains a LinkedIn link it cannot read" do
    post base, params: { key: "linkedin", profile: "https://www.linkedin.com/in/someone", name: "Someone" }, headers: headers, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.dig("error", "message")).to include("urn:li:person")
  end

  it "does not return another workspace's profiles" do
    other = create(:mention_profile)

    get base, params: { ids: other.id }, headers: headers

    expect(response.parsed_body["data"]).to eq([])
  end

  it "suggests the people tagged before" do
    create(:mention_profile, workspace: workspace, name: "Pat Doe", last_used_at: 1.hour.ago)

    get "#{base}/suggestions", params: { q: "pa" }, headers: headers

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["data"].pluck("name")).to eq(["Pat Doe"])
  end

  it "is closed to people outside the workspace" do
    get "#{base}/suggestions", params: { q: "pa" }, headers: auth_headers_for(create(:user))

    expect(response.status).to be_in([403, 404])
  end
end
