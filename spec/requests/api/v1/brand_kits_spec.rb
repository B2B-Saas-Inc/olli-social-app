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

  describe "Google fonts" do
    include ActiveJob::TestHelper

    it "takes any Google Fonts family by name, spelled as Google spells it", :aggregate_failures do
      patch base, params: { brand_kit: { fonts: { heading: "lora", body: "IBM Plex Sans" } } },
                  headers: auth_headers_for(admin), as: :json

      expect(response).to have_http_status(:ok)
      kit = response.parsed_body["data"]
      expect(kit["fonts"]).to eq("heading" => "Lora", "body" => "IBM Plex Sans")
      expect(kit["font_sources"]).to eq(
        "heading" => { "family" => "Lora", "source" => "google", "category" => "serif", "weights" => [400, 500, 600, 700],
                       "italic" => true },
        "body" => { "family" => "IBM Plex Sans", "source" => "google", "category" => "sans-serif",
                    "weights" => [100, 200, 300, 400, 500, 600, 700], "italic" => true }
      )
    end

    it "queues Olli's own copy of a Google family the kit now uses" do
      expect do
        patch base, params: { brand_kit: { fonts: { heading: "Lora" } } }, headers: auth_headers_for(admin), as: :json
      end.to have_enqueued_job(BrandFonts::GoogleFilesJob).with("Lora")
    end

    it "refuses a font that is neither on Google Fonts nor uploaded, and keeps the kit as it was", :aggregate_failures do
      BrandKit.new(workspace).update!(fonts: { heading: "Oswald" })

      patch base, params: { brand_kit: { fonts: { heading: "Not A Real Font 123" }, palette: { primary: "#000000" } } },
                  headers: auth_headers_for(admin), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("UNKNOWN_FONT")
      expect(response.parsed_body.dig("error", "message")).to include("Not A Real Font 123")
      expect(BrandKit.new(workspace.reload).to_h.dig("fonts", "heading")).to eq("Oswald")
      expect(BrandKit.new(workspace).to_h.dig("palette", "primary")).not_to eq("#000000")
    end

    it "reads a kit saved before any font could be chosen exactly as before" do
      workspace.update!(settings: { "brand_kit" => { "fonts" => { "heading" => "Bebas Neue", "body" => "Lato" } } })

      get base, headers: auth_headers_for(member)

      expect(response.parsed_body.dig("data", "fonts")).to eq("heading" => "Bebas Neue", "body" => "Lato")
    end

    it "lists the catalog for the picker, most popular first", :aggregate_failures do
      get "#{base}/google_fonts", headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      fonts = response.parsed_body["data"]
      expect(fonts.size).to be > 1500
      expect(fonts.first).to include("family" => "Roboto", "category" => "sans-serif", "italic" => true)
      expect(fonts.pluck("family")).to include("Lora", "Bebas Neue", "Inter")
    end

    it "reads the catalog from the Google Fonts Developer API when a key is set", :aggregate_failures do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with("GOOGLE_FONTS_API_KEY", nil).and_return("test-key")
      stub_request(:get, %r{\Ahttps://www\.googleapis\.com/webfonts/v1/webfonts})
        .with(query: hash_including("key" => "test-key"))
        .to_return(status: 200, headers: { "Content-Type" => "application/json" },
                   body: { items: [{ family: "Brand New Sans", category: "sans-serif", variants: %w[regular 700 italic] }] }.to_json)

      get "#{base}/google_fonts", headers: auth_headers_for(member)

      expect(response.parsed_body["data"]).to eq(
        [{ "family" => "Brand New Sans", "category" => "sans-serif", "weights" => [400, 700], "italic" => true }]
      )
    end

    it "falls back to the bundled catalog when the API fails" do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with("GOOGLE_FONTS_API_KEY", nil).and_return("test-key")
      stub_request(:get, %r{\Ahttps://www\.googleapis\.com/webfonts/v1/webfonts}).to_return(status: 403, body: "{}")

      get "#{base}/google_fonts", headers: auth_headers_for(member)

      expect(response.parsed_body["data"].size).to be > 1500
    end
  end
end
