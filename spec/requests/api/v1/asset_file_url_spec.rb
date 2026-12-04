# frozen_string_literal: true

require "rails_helper"

# The web app's asset library puts file_url straight into an <img>.
RSpec.describe "Asset file_url", type: :request do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:path) { "/v1/workspaces/#{workspace.id}/assets" }
  let(:png) { "\x89PNG\r\n\x1A\nimage".b }

  def upload_asset
    file = Rack::Test::UploadedFile.new(StringIO.new(png), "image/png", true, original_filename: "photo.png")

    post path, params: { asset: { name: "Photo", asset_type: "image", file: file } }, headers: auth_headers_for(user)
  end

  def file_url
    response.parsed_body.dig("data", "attributes", "file_url")
  end

  def asset_id
    response.parsed_body.dig("data", "id")
  end

  it "returns a file_url on the API's public host that serves the file" do
    upload_asset

    expect(response).to have_http_status(:created)
    public_host = Rails.application.config.action_mailer.default_url_options.fetch(:host)
    expect(URI(file_url)).to have_attributes(host: public_host, port: 80)

    # An <img> tag sends no Authorization header.
    host! public_host
    get URI(file_url).path
    expect(response).to have_http_status(:found)
    get response.location
    expect(response).to have_http_status(:ok)
    expect(response.body.b).to eq(png)
  end

  it "builds file_url with the protocol of the public host, in every asset response" do
    upload_asset
    id = asset_id
    allow(Rails.application.config.action_mailer)
      .to receive(:default_url_options).and_return(host: "api.example.test", protocol: "https")
    expected = start_with("https://api.example.test/rails/active_storage/blobs/")

    get "#{path}/#{id}", headers: auth_headers_for(user)
    expect(file_url).to expected

    patch "#{path}/#{id}", params: { asset: { name: "Renamed" } }, headers: auth_headers_for(user), as: :json
    expect(file_url).to expected

    get path, headers: auth_headers_for(user)
    expect(response.parsed_body.dig("data", 0, "attributes", "file_url")).to expected
  end

  it "returns no file_url for an asset without a file" do
    post path, params: { asset: { name: "Docs", asset_type: "link", url: "https://example.com" } },
               headers: auth_headers_for(user), as: :json

    expect(response).to have_http_status(:created)
    expect(file_url).to be_nil
  end
end
