# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Workspace logo upload", type: :request do
  let(:owner) { create(:user) }
  let!(:workspace) do
    create(:workspace, owner: owner, description: "Before", settings: { "ai_instructions" => "Be brief" })
  end
  let(:png) { "\x89PNG\r\n\x1A\nlogo".b }

  def upload_logo
    file = Rack::Test::UploadedFile.new(StringIO.new(png), "image/png", true, original_filename: "logo.png")

    patch "/v1/workspaces/#{workspace.id}",
          params: { workspace: { logo_attachment: file } },
          headers: auth_headers_for(owner)
  end

  def logo_url
    response.parsed_body.dig("data", "attributes", "logo_url")
  end

  it "stores the logo sent by itself and leaves the rest of the workspace alone" do
    upload_logo

    expect(response).to have_http_status(:ok)
    expect(workspace.reload.logo_attachment.download.b).to eq(png)
    expect(workspace.description).to eq("Before")
    expect(workspace.settings).to eq("ai_instructions" => "Be brief")
  end

  it "returns a logo_url on the API's public host that serves the file" do
    upload_logo

    public_host = Rails.application.config.action_mailer.default_url_options.fetch(:host)
    expect(URI(logo_url).host).to eq(public_host)
    expect(URI(logo_url).port).to eq(80)

    # An <img> tag sends no Authorization header.
    host! public_host
    get URI(logo_url).path
    expect(response).to have_http_status(:found)
    get response.location
    expect(response).to have_http_status(:ok)
    expect(response.body.b).to eq(png)
  end

  it "builds logo_url with the protocol of the public host" do
    upload_logo
    allow(Rails.application.config.action_mailer)
      .to receive(:default_url_options).and_return(host: "api.example.test", protocol: "https")

    get "/v1/workspaces/#{workspace.id}", headers: auth_headers_for(owner)

    expect(logo_url).to start_with("https://api.example.test/rails/active_storage/blobs/")
  end

  it "returns no logo_url before a logo is uploaded" do
    get "/v1/workspaces/#{workspace.id}", headers: auth_headers_for(owner)

    expect(response).to have_http_status(:ok)
    expect(logo_url).to be_nil
  end
end
