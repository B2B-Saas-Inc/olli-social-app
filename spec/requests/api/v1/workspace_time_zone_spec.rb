# frozen_string_literal: true

require "rails_helper"

# Posting windows, goal weeks and streaks follow the workspace's time zone
# (spec 11.8). It is an IANA name and starts as UTC.
RSpec.describe "Workspace time zone", type: :request do
  let(:owner) { create(:user) }
  let(:workspace) { create(:workspace, owner: owner) }

  def update_time_zone(value, as: owner)
    patch "/v1/workspaces/#{workspace.id}", params: { workspace: { time_zone: value } },
                                            headers: auth_headers_for(as), as: :json
  end

  it "starts as UTC and is returned with the workspace" do
    get "/v1/workspaces/#{workspace.id}", headers: auth_headers_for(owner)

    expect(response.parsed_body.dig("data", "attributes", "time_zone")).to eq("UTC")
  end

  it "saves a known zone" do
    update_time_zone("Europe/London")

    expect(response).to have_http_status(:ok)
    expect(workspace.reload.time_zone).to eq("Europe/London")
    expect(workspace.tz.tzinfo.name).to eq("Europe/London")
  end

  it "refuses a name that is not a time zone" do
    update_time_zone("Mars/Olympus")

    expect(response).to have_http_status(:unprocessable_content)
    expect(workspace.reload.time_zone).to eq("UTC")
  end

  it "is not changed by a member" do
    update_time_zone("Asia/Tokyo", as: member_of(workspace))

    expect(response.status).to be_in([403, 404])
    expect(workspace.reload.time_zone).to eq("UTC")
  end
end
