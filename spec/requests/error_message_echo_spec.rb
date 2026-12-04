# frozen_string_literal: true

require "rails_helper"

# Error responses must not repeat internals or caller text. Fixed in dcc3cab and
# fcc8c64, lost in merges 2bc17b1 and 60a060f.
RSpec.describe "Error messages", type: :request do
  let(:workspace) { create(:workspace) }
  let(:headers) { auth_headers_for(workspace.owner) }

  it "does not describe the query when a record is missing" do
    get "/v1/workspaces/#{workspace.slug}/drafts/#{SecureRandom.uuid}", headers: headers

    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body["error"]).to eq("code" => "NOT_FOUND", "message" => "Resource not found")
  end

  it "answers a missing workspace the same way" do
    get "/v1/workspaces/no-such-workspace/drafts", headers: headers

    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body.dig("error", "message")).to eq("Resource not found")
  end

  # No route reaches this action today, so it is called directly.
  it "does not repeat the message parameter of a failed OAuth sign-in" do
    env = Rack::MockRequest.env_for("/v1/auth/failure?message=pay+us+at+example.test")
    status, _headers, body = Api::V1::Auth::OmniauthCallbacksController.action(:failure).call(env)

    expect(status).to eq(401)
    expect(JSON.parse(body.each.to_a.join).dig("error", "message")).to eq("OAuth authentication failed.")
  end
end
