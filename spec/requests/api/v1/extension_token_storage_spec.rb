# frozen_string_literal: true

require "rails_helper"

# Only a digest of an extension token is stored, and the token is shown once.
# Added in 6922284, lost in merge 2bc17b1: tokens sat in the table as sent and
# every GET returned them.
RSpec.describe "Extension token storage", type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:member) { member_of(workspace) }
  let(:path) { "/v1/workspaces/#{workspace.slug}/extension_token" }

  def generate
    post path, headers: auth_headers_for(member)
    expect(response).to have_http_status(:created)
    response.parsed_body.dig("data", "attributes", "token")
  end

  def stored_values
    ActiveRecord::Base.connection.select_all("SELECT * FROM extension_tokens").to_a.flat_map(&:values).map(&:to_s)
  end

  def connect(value)
    get "/v1/extension/status", headers: { "X-Olli-Extension-Token" => value }
    response
  end

  it "stores a SHA-256 digest and not the token" do
    token = generate

    expect(stored_values).not_to include(token)
    expect(stored_values).to include(Digest::SHA256.hexdigest(token))
  end

  it "does not show the token again" do
    token = generate

    get path, headers: auth_headers_for(member)

    expect(response.parsed_body.dig("data", "attributes")).not_to have_key("token")
    expect(response.body).not_to include(token)
    expect(response.body).not_to include(Digest::SHA256.hexdigest(token))
  end

  it "accepts the token and not what is stored" do
    token = generate

    expect(connect(token)).to have_http_status(:ok)
    expect(connect(Digest::SHA256.hexdigest(token))).to have_http_status(:unauthorized)
  end

  it "refuses a token sent as something other than text" do
    get "/v1/extension/status", params: { extension_token: ["x"] }

    expect(response).to have_http_status(:unauthorized)
  end
end
