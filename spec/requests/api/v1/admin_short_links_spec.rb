# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Turning off short links" do
  let(:superadmin) { create(:user, :superadmin) }

  it "turns off one link by its address" do
    link = create(:short_link, code: "Ab12cd3")

    post "/v1/admin/short_links/disable", headers: auth_headers_for(superadmin), as: :json,
                                          params: { url: "https://olli.link/Ab12cd3", reason: "phishing report" }

    expect(response.parsed_body.dig("data", "disabled")).to eq(1)
    expect(link.reload).to have_attributes(disabled?: true, disabled_reason: "phishing report")
  end

  it "turns off every link of a workspace" do
    link = create(:short_link)
    create(:short_link, workspace: link.workspace)

    post "/v1/admin/short_links/disable", headers: auth_headers_for(superadmin), as: :json,
                                          params: { workspace_id: link.workspace_id, reason: "abuse" }

    expect(link.workspace.short_links.enabled.count).to eq(0)
  end

  it "is for superadmins only" do
    post "/v1/admin/short_links/disable", headers: auth_headers_for(create(:user)), as: :json, params: { url: "x", reason: "y" }

    expect(response).to have_http_status(:forbidden)
  end
end
