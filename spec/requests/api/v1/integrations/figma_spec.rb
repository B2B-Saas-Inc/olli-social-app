# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Figma connection", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}/integrations/figma" }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  before do
    put_on_plan(workspace, "team")
    allow(Rails).to receive(:cache).and_return(cache)
    stub_const("ENV", ENV.to_h.merge(
                        "FRONTEND_URL" => "https://app.test", "FIGMA_CLIENT_ID" => "fid", "FIGMA_CLIENT_SECRET" => "fsecret",
                        "FIGMA_REDIRECT_URI" => "https://api.test/v1/integrations/figma/callback"
                      ))
  end

  def authorize_query
    get "#{base}/authorize", headers: auth_headers_for(member)
    Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)
  end

  def redirect_query = Rack::Utils.parse_query(URI(response.location).query)

  it "sends the person to Figma for read-only access, with a PKCE challenge", :aggregate_failures do
    query = authorize_query

    expect(response.parsed_body.dig("data", "authorize_url")).to start_with("https://www.figma.com/oauth?")
    expect(query).to include("client_id" => "fid", "response_type" => "code", "scope" => "file_content:read current_user:read",
                             "code_challenge_method" => "S256")
    expect(query["code_challenge"]).to be_present
  end

  it "saves the sign-in for that person and returns them to Studio", :aggregate_failures do
    state = authorize_query.fetch("state")
    exchange = stub_request(:post, "https://api.figma.com/v1/oauth/token")
               .with(basic_auth: %w[fid fsecret], body: hash_including("code" => "c1", "grant_type" => "authorization_code"))
               .to_return(body: { access_token: "at", refresh_token: "rt", expires_in: 7_776_000, user_id_string: "42" }.to_json)
    stub_request(:get, "https://api.figma.com/v1/me").with(headers: { "Authorization" => "Bearer at" })
                                                     .to_return(body: { id: "42", handle: "Dana Designer" }.to_json)

    get "/v1/integrations/figma/callback", params: { code: "c1", state: state }

    expect(exchange.with { |request| Rack::Utils.parse_query(request.body)["code_verifier"].present? }).to have_been_requested
    expect(response.location).to start_with("https://app.test/app/#{workspace.slug}/studio?")
    expect(redirect_query).to eq("figma" => "connected")
    connection = workspace.figma_connections.sole
    expect(connection).to have_attributes(user: member, access_token: "at", refresh_token: "rt", figma_user_id: "42", handle: "Dana Designer")
    expect(connection.encrypted_access_token).not_to include("at")

    get "#{base}/status", headers: auth_headers_for(member)
    expect(response.parsed_body["data"]).to eq("configured" => true, "connected" => true, "handle" => "Dana Designer")
  end

  it "takes a sign-in link only once", :aggregate_failures do
    state = authorize_query.fetch("state")
    stub_request(:post, "https://api.figma.com/v1/oauth/token").to_return(status: 400, body: "{}")

    get "/v1/integrations/figma/callback", params: { code: "c1", state: state }
    expect(redirect_query).to include("figma" => "error", "message" => "Figma did not complete the sign-in. Try connecting again.")

    get "/v1/integrations/figma/callback", params: { code: "c1", state: state }
    expect(redirect_query["message"]).to include("expired")
    expect(workspace.figma_connections).to be_empty
  end

  it "keeps one person's sign-in from another, and removes it on disconnect", :aggregate_failures do
    workspace.figma_connections.create!(user: workspace.owner, access_token: "owner-token", handle: "Owner")

    get "#{base}/status", headers: auth_headers_for(member)
    expect(response.parsed_body["data"]).to include("connected" => false, "handle" => nil)

    delete "#{base}/disconnect", headers: auth_headers_for(workspace.owner)
    expect(response).to have_http_status(:ok)
    expect(FigmaConnection.count).to eq(0)
  end

  it "says when the server has no Figma app set up", :aggregate_failures do
    stub_const("ENV", ENV.to_h.except("FIGMA_CLIENT_ID"))

    get "#{base}/status", headers: auth_headers_for(member)
    expect(response.parsed_body.dig("data", "configured")).to be(false)

    get "#{base}/authorize", headers: auth_headers_for(member)
    expect(response.parsed_body.dig("error", "code")).to eq("PLATFORM_NOT_CONFIGURED")
  end

  it "is closed on the Free plan" do
    WorkspaceSubscription.where(workspace_id: workspace.id).delete_all

    get "#{base}/status", headers: auth_headers_for(member)

    expect(response).to have_http_status(:forbidden)
  end
end
