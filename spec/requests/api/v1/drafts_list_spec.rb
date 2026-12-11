# frozen_string_literal: true

require "rails_helper"

# The Drafts page's state sentence (spec 5.4, 4.4) counts the whole list, so
# the list reports how many drafts have a publish time beside its pagination.
RSpec.describe "Drafts list", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/drafts" }

  it "counts the drafts with a publish time across every page" do
    create_list(:draft, 3, workspace: workspace, user: member)
    create(:draft, workspace: workspace, user: member, scheduled_for: 2.days.from_now)

    get path, params: { per_page: 2 }, headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["data"].size).to eq(2)
    expect(response.parsed_body["meta"]).to include("total_count" => 4, "scheduled_count" => 1)
  end

  it "counts only what the filters keep" do
    create(:draft, workspace: workspace, user: member, platform: "twitter", scheduled_for: 2.days.from_now)
    create(:draft, workspace: workspace, user: member, platform: "linkedin", scheduled_for: 2.days.from_now)

    get path, params: { platform: "twitter" }, headers: auth_headers_for(member)

    expect(response.parsed_body["meta"]).to include("total_count" => 1, "scheduled_count" => 1)
  end
end
