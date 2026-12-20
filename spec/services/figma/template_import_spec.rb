# frozen_string_literal: true

require "rails_helper"

RSpec.describe Figma::TemplateImport do
  let(:workspace) { create(:workspace) }
  let(:user) { workspace.owner }
  let(:template) do
    workspace.studio_templates.create!(name: "Figma design", created_by: user, origin: "figma",
                                       source_ref: { "file_key" => "FILEKEY123456", "node_id" => "1:1" })
  end
  let(:png) { Rails.root.join("spec/fixtures/files/studio_post.png").binread }
  let(:frame) do
    box = ->(x, y, w, h) { { "x" => x, "y" => y, "width" => w, "height" => h } }
    black = { "type" => "SOLID", "color" => { "r" => 0, "g" => 0, "b" => 0, "a" => 1 } }
    { "id" => "1:1", "name" => "Launch post", "type" => "FRAME", "absoluteBoundingBox" => box.call(0, 0, 1080, 1080), "fills" => [],
      "children" => [
        { "id" => "1:2", "name" => "Photo", "type" => "RECTANGLE", "absoluteBoundingBox" => box.call(0, 0, 1080, 600),
          "fills" => [{ "type" => "IMAGE", "imageRef" => "ref-1" }] },
        { "id" => "1:3", "name" => "Icon", "type" => "VECTOR", "absoluteBoundingBox" => box.call(900, 700, 64, 64), "fills" => [black] },
        { "id" => "1:4", "name" => "Headline", "type" => "TEXT", "characters" => "We raised", "fills" => [black],
          "absoluteBoundingBox" => box.call(80, 700, 700, 100), "style" => { "fontSize" => 80, "lineHeightPx" => 96 } }
      ] }
  end
  let(:files) { "https://api.figma.com/v1/files/FILEKEY123456" }

  before do
    workspace.figma_connections.create!(user: user, access_token: "figma-token", token_expires_at: 30.days.from_now)
    allow(Studio::TemplateBuild).to receive(:add_thumbnail)
    allow(Figma::PictureFetch).to receive(:call) { |address| address.present? ? png : nil }
    stub_request(:get, "#{files}/nodes").with(query: { ids: "1:1" }, headers: { "Authorization" => "Bearer figma-token" })
                                        .to_return(body: { nodes: { "1:1" => { document: frame } } }.to_json)
    drawn = { images: { "1:3" => "https://s3.test/icon.png", "1:1" => "https://s3.test/frame.png" } }
    stub_request(:get, "https://api.figma.com/v1/images/FILEKEY123456").with(query: hash_including("ids" => "1:3,1:1", "format" => "png"))
                                                                       .to_return(body: drawn.to_json)
    stub_request(:get, "#{files}/images").to_return(body: { meta: { images: { "ref-1" => "https://s3.test/photo.png" } } }.to_json)
  end

  it "builds the template from the frame, with its pictures in the Library", :aggregate_failures do
    described_class.new(template: template, user: user).call

    template.reload
    expect(template).to have_attributes(status: "ready", name: "Launch post", source_box: [0.0, 0.0, 1.0, 1.0])
    expect(template.source_image).to be_attached
    layers = template.definition["layers"].index_by { |layer| layer["name"] }
    expect(layers.keys).to eq(%w[Photo Icon Headline])
    assets = workspace.assets.where(id: [layers["Photo"]["asset_id"], layers["Icon"]["asset_id"]])
    expect(assets.count).to eq(2)
    expect(assets.first.tags).to eq(%w[studio figma])
    expect(template.definition["fields"].pluck("key")).to eq(%w[photo headline])
    expect(workspace.ai_usage_logs).to be_empty
  end

  it "keeps a name the person gave" do
    template.update!(name: "My card")

    described_class.new(template: template, user: user).call

    expect(template.reload.name).to eq("My card")
  end

  it "leaves out a drawn picture it could not fetch, and keeps a picture slot empty", :aggregate_failures do
    allow(Figma::PictureFetch).to receive(:call).and_return(nil)

    described_class.new(template: template, user: user).call

    layers = template.reload.definition["layers"]
    expect(layers.pluck("name")).to eq(%w[Photo Headline])
    expect(layers.first).not_to have_key("asset_id")
  end

  it "passes on why Figma would not open the file" do
    stub_request(:get, "#{files}/nodes").with(query: { ids: "1:1" }).to_return(status: 403, body: "{}")

    expect { described_class.new(template: template, user: user).call }.to raise_error(Figma::Error, /would not open this file/)
  end

  it "says when Figma is limiting the account, and for how long" do
    stub_request(:get, "#{files}/nodes").with(query: { ids: "1:1" }).to_return(status: 429, headers: { "Retry-After" => "600" }, body: "{}")

    expect { described_class.new(template: template, user: user).call }.to raise_error(Figma::Error, /about 10 minutes/)
  end

  it "renews a sign-in that is about to run out before reading" do
    stub_const("ENV", ENV.to_h.merge("FIGMA_CLIENT_ID" => "id", "FIGMA_CLIENT_SECRET" => "secret",
                                     "FIGMA_REDIRECT_URI" => "https://api.test/v1/integrations/figma/callback"))
    workspace.figma_connections.sole.update!(token_expires_at: 1.minute.from_now, refresh_token: "refresh")
    renewed = { access_token: "figma-token", expires_in: 7_776_000 }
    renewal = stub_request(:post, "https://api.figma.com/v1/oauth/refresh").with(body: { "refresh_token" => "refresh" })
                                                                           .to_return(body: renewed.to_json)

    described_class.new(template: template, user: user).call

    expect(renewal).to have_been_requested
    expect(workspace.figma_connections.sole.token_expires_at).to be > 80.days.from_now
  end

  it "fails the job's template with the reason" do
    stub_request(:get, "#{files}/nodes").with(query: { ids: "1:1" }).to_return(status: 404, body: "{}")

    StudioFigmaImportJob.perform_now(template.id, user.id)

    expect(template.reload).to have_attributes(status: "failed", failure_reason: "Figma could not find that file. Check the link.")
  end
end
