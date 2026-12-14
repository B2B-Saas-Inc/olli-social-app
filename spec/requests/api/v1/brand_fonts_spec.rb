# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Brand fonts" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:admin) { workspace.owner }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/brand_kit/fonts" }
  let(:ttf) { Rails.root.join("spec/fixtures/files/brand_font.ttf") }
  let(:woff2) { Rails.root.join("spec/fixtures/files/brand_font.woff2") }
  let(:png) { Rails.root.join("spec/fixtures/files/studio_post.png") }

  def upload(path, name: File.basename(path), type: "application/octet-stream", as: admin, **fields)
    post base, params: { file: Rack::Test::UploadedFile.new(path, type, original_filename: name),
                         family: "Acme Sans", weight: 400, style: "normal" }.merge(fields),
               headers: auth_headers_for(as)
  end

  describe "uploading" do
    it "keeps a TTF file under the family, weight and style given", :aggregate_failures do
      upload(ttf, family: "  Acme   Sans ", weight: 700, style: "italic", category: "serif")

      expect(response).to have_http_status(:created)
      data = response.parsed_body["data"]
      expect(data).to include("family" => "Acme Sans", "weight" => 700, "style" => "italic", "category" => "serif",
                              "format" => "ttf", "size_bytes" => ttf.size)
      font = workspace.brand_fonts.sole
      expect(font.file.blob.content_type).to eq("font/ttf")
      expect(font.uploader).to eq(admin)
    end

    it "reads the format from the bytes, whatever the browser said it was", :aggregate_failures do
      upload(woff2, name: "acme.ttf", type: "font/ttf")

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("data", "format")).to eq("woff2")
    end

    it "refuses a file that isn't a font, even named like one", :aggregate_failures do
      upload(png, name: "acme.woff2", type: "font/woff2")

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("INVALID_FONT")
      expect(response.parsed_body.dig("error", "message")).to include("WOFF2, WOFF, TTF or OTF")
      expect(workspace.brand_fonts).to be_empty
    end

    it "refuses a file over the size limit", :aggregate_failures do
      stub_const("BrandFont::MAX_BYTES", 1.kilobyte)
      upload(ttf)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("INVALID_FONT")
      expect(workspace.brand_fonts).to be_empty
    end

    it "asks for a file", :aggregate_failures do
      post base, params: { family: "Acme Sans" }, headers: auth_headers_for(admin)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "message")).to eq("Choose a font file to upload.")
    end

    it "refuses a family name that would need escaping, and a weight that isn't one", :aggregate_failures do
      upload(ttf, family: 'Acme"; }')
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "message")).to include("Family can use letters")

      upload(ttf, weight: 450)
      expect(response).to have_http_status(:unprocessable_content)
      expect(workspace.brand_fonts).to be_empty
    end

    it "keeps one file per weight and style of a family", :aggregate_failures do
      upload(ttf)
      upload(woff2, family: "acme sans")

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "message")).to include("already uploaded")
      expect(workspace.brand_fonts.count).to eq(1)
    end

    it "is for admins" do
      upload(ttf, as: member)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "reading" do
    let!(:font) { create(:brand_font, workspace: workspace) }

    it "lists the workspace's fonts to any member, and in the brand kit", :aggregate_failures do
      create(:brand_font, workspace: create(:workspace), family: "Someone Else")

      get base, headers: auth_headers_for(member)
      expect(response.parsed_body["data"].pluck("family")).to eq(["Acme Sans"])

      get "/v1/workspaces/#{workspace.slug}/brand_kit", headers: auth_headers_for(member)
      expect(response.parsed_body.dig("data", "uploaded_fonts").pluck("id")).to eq([font.id])
    end

    it "serves a font's bytes to a member, for the browser to load", :aggregate_failures do
      get "#{base}/#{font.id}/file", headers: auth_headers_for(member)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("font/ttf")
      expect(response.body.bytesize).to eq(ttf.size)
    end
  end

  describe "another workspace's font" do
    let(:other) { create(:workspace) }
    let!(:theirs) { create(:brand_font, workspace: other, family: "Their Sans") }

    it "can't be read or deleted through this workspace", :aggregate_failures do
      get "#{base}/#{theirs.id}/file", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:not_found)

      delete "#{base}/#{theirs.id}", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:not_found)
      expect(theirs.reload).to be_persisted
    end

    it "can't be read through the other workspace by someone outside it" do
      get "/v1/workspaces/#{other.slug}/brand_kit/fonts/#{theirs.id}/file", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:not_found).or have_http_status(:forbidden)
    end

    it "can't be chosen for this workspace's brand kit", :aggregate_failures do
      patch "/v1/workspaces/#{workspace.slug}/brand_kit",
            params: { brand_kit: { fonts: { heading: "Their Sans" } } }, headers: auth_headers_for(admin), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("UNKNOWN_FONT")
    end
  end

  describe "using an upload in the brand kit" do
    let(:kit_path) { "/v1/workspaces/#{workspace.slug}/brand_kit" }

    it "names the family in the kit, and falls back to Inter once its files are deleted", :aggregate_failures do
      font = create(:brand_font, workspace: workspace, category: "serif")

      patch kit_path, params: { brand_kit: { fonts: { heading: "acme sans" } } }, headers: auth_headers_for(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "fonts", "heading")).to eq("Acme Sans")
      expect(response.parsed_body.dig("data", "font_sources", "heading"))
        .to eq("family" => "Acme Sans", "source" => "upload", "category" => "serif")

      delete "#{base}/#{font.id}", headers: auth_headers_for(admin)
      expect(response).to have_http_status(:no_content)

      get kit_path, headers: auth_headers_for(member)
      expect(response.parsed_body.dig("data", "fonts", "heading")).to eq("Inter")
    end

    it "prefers the upload to a Google family of the same name" do
      create(:brand_font, workspace: workspace, family: "Lora")

      kit = BrandKit.new(workspace).update!(fonts: { body: "Lora" })

      expect(kit.dig("font_sources", "body", "source")).to eq("upload")
    end

    it "doesn't let a member delete a font" do
      font = create(:brand_font, workspace: workspace)

      delete "#{base}/#{font.id}", headers: auth_headers_for(member)

      expect(response).to have_http_status(:forbidden)
    end
  end
end
