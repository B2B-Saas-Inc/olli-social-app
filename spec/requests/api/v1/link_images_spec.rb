# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Draft link images" do
  let(:workspace) { create(:workspace) }
  let(:url) { "https://article.example/story" }
  let(:path) { "/v1/workspaces/#{workspace.id}/assets/link_image" }
  let(:image) { Rails.root.join("extension/icons/icon-16.png").binread }

  before do
    allow(Addrinfo).to receive(:getaddrinfo).and_call_original
    allow(Addrinfo).to receive(:getaddrinfo).with("article.example", 443, :INET, :STREAM)
                                            .and_return([Addrinfo.ip("93.184.216.34")])
  end

  def submit(link = url)
    post path, params: { url: link }, headers: auth_headers_for(workspace.owner)
  end

  it "imports a real workspace attachment using the article's relative OG image" do
    stub_request(:get, url).to_return(body: '<meta property="og:image" content="/cover">', headers: { "Content-Type" => "text/html" })
    stub_request(:get, "https://article.example/cover").to_return(body: image, headers: { "Content-Type" => "image/png" })
    expect { submit }.to change(workspace.assets, :count).by(1)
    expect(response).to have_http_status(:created)
    expect(workspace.assets.last.file.download).to eq(image)
  end

  it "does not import a non-image or a redirect to a private host" do
    stub_request(:get, url).to_return(status: 302, headers: { "Location" => "http://127.0.0.1/" })
    expect { submit }.not_to change(Asset, :count)
    expect(response).to have_http_status(:no_content)
    expect(a_request(:get, "http://127.0.0.1/")).not_to have_been_made
    stub_request(:get, url).to_return(body: '<meta property="og:image" content="/cover">', headers: { "Content-Type" => "text/html" })
    stub_request(:get, "https://article.example/cover").to_return(body: "Not an image", headers: { "Content-Type" => "image/png" })
    expect { submit }.not_to change(Asset, :count)
    expect(response).to have_http_status(:no_content)
  end
end
