# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Connecting X needs the Team plan" do
  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:authorize_path) { "/v1/workspaces/#{workspace.slug}/integrations/twitter/authorize" }

  before do
    stub_twitter_env
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
  end

  it "refuses to start an X sign-in on the Free plan and says how to get it" do
    get authorize_path, headers: auth_headers_for(member)

    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body).to include("error" => Social::XAccess::MESSAGE, "code" => "feature_not_available",
                                            "feature" => "x_publishing", "upgrade_url" => "/billing")
  end

  it "does not finish a sign-in started before the workspace left the Team plan" do
    put_on_plan(workspace, "team")
    get authorize_path, headers: auth_headers_for(member)
    expect(response).to have_http_status(:ok)
    state = Rack::Utils.parse_query(URI(response.parsed_body.dig("data", "authorize_url")).query)["state"]
    workspace.workspace_subscription.destroy!
    token = stub_request(:post, "https://api.x.com/2/oauth2/token")

    get "/v1/integrations/twitter/callback", params: { code: "c", state: state }

    expect(response.location).to include("status=error", "message=X+needs+the+Team+plan")
    expect(token).not_to have_been_requested
    expect(workspace.integrations.where(platform: "twitter")).to be_empty
  end
end
