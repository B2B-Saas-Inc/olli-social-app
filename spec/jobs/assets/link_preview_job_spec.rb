# frozen_string_literal: true

require "rails_helper"

RSpec.describe Assets::LinkPreviewJob do
  let(:workspace) { create(:workspace) }
  let(:url) { "https://article.example/story" }
  let(:png) { Rails.root.join("extension/icons/icon-16.png").binread }
  let(:asset) { workspace.assets.create!(name: "Story", asset_type: :link, url: url, uploaded_by_id: workspace.owner_id) }

  before do
    allow(Addrinfo).to receive(:getaddrinfo).and_call_original
    allow(Addrinfo).to receive(:getaddrinfo).with("article.example", 443, :INET, :STREAM)
                                            .and_return([Addrinfo.ip("93.184.216.34")])
  end

  def page(head)
    stub_request(:get, url).to_return(body: "<html><head>#{head}</head></html>", headers: { "Content-Type" => "text/html" })
  end

  it "stores the page's og:image as a JPEG thumbnail" do
    page('<meta property="og:image" content="/cover.png">')
    stub_request(:get, "https://article.example/cover.png").to_return(body: png, headers: { "Content-Type" => "image/png" })
    described_class.perform_now(asset.id)

    asset.reload
    expect(asset).to have_attributes(thumbnail_kind: "og_image", preview_status: "ready")
    expect(asset.thumbnail.blob.content_type).to eq("image/jpeg")
    expect(asset.thumbnail.download).to start_with("\xFF\xD8".b)
  end

  it "falls back to twitter:image and link rel=image_src" do
    page('<link rel="image_src" href="https://article.example/side.png">')
    stub_request(:get, "https://article.example/side.png").to_return(body: png, headers: { "Content-Type" => "image/png" })
    described_class.perform_now(asset.id)

    expect(asset.reload.thumbnail_kind).to eq("og_image")
  end

  it "leaves the chain icon when the page names no image, and drops an old one" do
    asset.thumbnail.attach(io: StringIO.new(png), filename: "old.png", content_type: "image/png")
    asset.update_columns(thumbnail_kind: "og_image")
    page("<title>No image</title>")
    described_class.perform_now(asset.id)

    expect(asset.reload).to have_attributes(preview_status: "none", thumbnail_kind: nil)
    expect(asset.thumbnail).not_to be_attached
  end

  it "never fetches from a private address, even after a redirect" do
    stub_request(:get, url).to_return(status: 302, headers: { "Location" => "http://169.254.169.254/latest/meta-data/" })
    described_class.perform_now(asset.id)

    expect(a_request(:get, "http://169.254.169.254/latest/meta-data/")).not_to have_been_made
    expect(asset.reload.preview_status).to eq("none")
  end

  it "refuses an image address on a private network" do
    allow(Addrinfo).to receive(:getaddrinfo).with("intranet.example", 80, :INET, :STREAM).and_return([Addrinfo.ip("10.0.0.5")])
    page('<meta property="og:image" content="http://intranet.example/secret.png">')
    described_class.perform_now(asset.id)

    expect(a_request(:get, "http://intranet.example/secret.png")).not_to have_been_made
    expect(asset.reload.thumbnail).not_to be_attached
  end

  it "rejects bytes that are not a picture and an image over 5 MB" do
    page('<meta property="og:image" content="/fake.png">')
    stub_request(:get, "https://article.example/fake.png").to_return(body: "<svg onload=alert(1)>", headers: { "Content-Type" => "image/png" })
    described_class.perform_now(asset.id)
    expect(asset.reload.thumbnail).not_to be_attached

    stub_request(:get, "https://article.example/fake.png")
      .to_return(body: "x" * 10, headers: { "Content-Type" => "image/png", "Content-Length" => 6.megabytes.to_s })
    described_class.perform_now(asset.id)
    expect(asset.reload.thumbnail).not_to be_attached
  end

  it "keeps an uploaded cover" do
    asset.update_columns(thumbnail_kind: "cover")
    described_class.perform_now(asset.id)

    expect(a_request(:get, url)).not_to have_been_made
  end
end
