# frozen_string_literal: true

require "rails_helper"

# The identity hash opens a user's support tickets from anywhere, and does not
# expire, so only that user's own sign-in may read it.
RSpec.describe "Support identity", type: :request do
  let(:secret) { "test-identity-secret" }
  let(:user) { create(:user) }

  before { stub_const("ENV", ENV.to_h.merge("POSTHOG_SUPPORT_IDENTITY_SECRET" => secret)) }

  def hash_for(someone)
    OpenSSL::HMAC.hexdigest("SHA256", secret, someone.id)
  end

  def read_identity(headers, params: {})
    get "/v1/profile/support_identity", headers: headers, params: params
  end

  it "gives a signed-in user their own identity, not to be cached" do
    read_identity(auth_headers_for(user))

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("data" => { "distinct_id" => user.id, "identity_hash" => hash_for(user) })
    expect(response.headers["Cache-Control"]).to eq("no-store")
  end

  it "answers for the signed-in user whoever the request names" do
    other = create(:user)

    read_identity(auth_headers_for(user), params: { user_id: other.id, distinct_id: other.id, id: other.id })

    expect(response.parsed_body.dig("data", "distinct_id")).to eq(user.id)
    expect(response.body).not_to include(hash_for(other))
  end

  it "is not tied to a workspace the request names" do
    read_identity(auth_headers_for(user), params: { workspace_id: create(:workspace).id })

    expect(response).to have_http_status(:ok)
  end

  it "gives nothing when identity verification is not configured" do
    stub_const("ENV", ENV.to_h.except("POSTHOG_SUPPORT_IDENTITY_SECRET"))

    read_identity(auth_headers_for(user))

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("data" => nil)
  end

  it "needs a sign-in" do
    read_identity({})

    expect(response).to have_http_status(:unauthorized)
    expect(response.body).not_to include("identity_hash")
  end

  it "refuses a suspended user" do
    headers = auth_headers_for(user)
    user.update!(disabled_at: Time.current)

    read_identity(headers)

    expect(response).to have_http_status(:unauthorized)
    expect(response.body).not_to include("identity_hash")
  end

  it "refuses an API key" do
    token = ApiKey.generate_for(user, name: "key").fetch(:token)

    read_identity({ "Authorization" => "Bearer #{token}" })

    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body.dig("error", "code")).to eq("API_KEY_NOT_ALLOWED")
    expect(response.body).not_to include("identity_hash")
  end

  it "refuses an admin impersonating the user" do
    workspace = create(:workspace, owner: user)
    post "/v1/admin/workspaces/#{workspace.id}/impersonate", headers: auth_headers_for(create(:user, :superadmin))
    token = response.parsed_body.fetch("token")

    read_identity({ "Authorization" => "Bearer #{token}" })

    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body.dig("error", "code")).to eq("IMPERSONATION_RESTRICTED")
    expect(response.body).not_to include(hash_for(user))
  end

  describe "logging" do
    let(:filter) { ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters) }

    # With identity verification, posthog-js names the user instead of the browser
    it "keeps the hash, the message and who sent it out of the logs" do
      logged = filter.filter(
        "identity_distinct_id" => user.id, "identity_hash" => hash_for(user), "message" => "Help",
        "traits" => { "name" => "Ada", "email" => "ada@example.com" }
      )

      expect(logged).to eq(
        "identity_distinct_id" => user.id, "identity_hash" => "[FILTERED]", "message" => "[FILTERED]",
        "traits" => { "name" => "[FILTERED]", "email" => "[FILTERED]" }
      )
    end

    it "keeps the hash out of a logged request path" do
      env = Rack::MockRequest.env_for(
        "/ingest/api/conversations/v1/widget/tickets?identity_distinct_id=#{user.id}&identity_hash=#{hash_for(user)}",
        "action_dispatch.parameter_filter" => Rails.application.config.filter_parameters
      )

      expect(ActionDispatch::Request.new(env).filtered_path).not_to include(hash_for(user))
    end
  end
end
