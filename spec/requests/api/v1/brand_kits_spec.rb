# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Brand kit" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/brand_kit" }
  let(:png) { Rails.root.join("spec/fixtures/files/studio_post.png") }

  def library_image
    workspace.assets.create!(name: "Photo", asset_type: :image, uploaded_by_id: admin.id).tap do |asset|
      asset.file.attach(io: png.open, filename: "p.png", content_type: "image/png")
    end
  end

  it "starts from defaults" do
    get base, headers: auth_headers_for(member)

    expect(response.parsed_body["data"]).to include("configured" => false, "logo_asset_id" => nil, "logo_url" => nil)
  end

  it "is open to a workspace on the Free plan, because it belongs to the company", :aggregate_failures do
    get base, headers: auth_headers_for(member)
    expect(response).to have_http_status(:ok)

    patch base, params: { brand_kit: { palette: { primary: "#112233" } } }, headers: auth_headers_for(admin), as: :json
    expect(response).to have_http_status(:ok)
  end

  it "cannot be changed by a member" do
    patch base, params: { brand_kit: { palette: { primary: "#ff0000" } } }, headers: auth_headers_for(member), as: :json

    expect(response).to have_http_status(:forbidden)
  end

  it "is changed by an admin, keeping only valid colours and fonts", :aggregate_failures do
    logo = library_image

    patch base,
          params: { brand_kit: { palette: { primary: "#ff0000", accent: "nope" }, fonts: { heading: "Oswald" },
                                 logo_asset_id: logo.id } },
          headers: auth_headers_for(admin), as: :json

    expect(response).to have_http_status(:ok)
    kit = response.parsed_body["data"]
    expect(kit["palette"]).to include("primary" => "#FF0000", "accent" => "#F59E0B")
    expect(kit["fonts"]).to eq("heading" => "Oswald", "body" => "Inter")
    expect(kit).to include("logo_asset_id" => logo.id, "configured" => true)
    expect(kit["logo_url"]).to be_present
  end

  it "uses the company logo when the kit has none of its own" do
    workspace.logo_attachment.attach(io: png.open, filename: "logo.png", content_type: "image/png")

    get base, headers: auth_headers_for(member)

    expect(response.parsed_body["data"]).to include("logo_asset_id" => nil, "logo_url" => be_present)
  end

  it "is still served at the address Studio used", :aggregate_failures do
    get "/v1/workspaces/#{workspace.slug}/studio/brand_kit", headers: auth_headers_for(member)

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["data"]).to include("configured" => false)
  end
end
