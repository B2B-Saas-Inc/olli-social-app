# frozen_string_literal: true

require "rails_helper"

# Impersonation tokens are short lived and kept away from actions that outlast
# the support session. Added in 3692b36, lost in merge 2bc17b1: the token was an
# ordinary 24 hour sign-in, whatever expires_at said.
RSpec.describe "Admin impersonation", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:admin) { create(:user, :superadmin) }
  let(:target) { create(:user, password: "password123!") }
  let(:workspace) { create(:workspace, owner: target) }
  let(:api_key) { ApiKey.generate_for(target, name: "kept").then { target.api_keys.last } }

  def impersonate
    post "/v1/admin/workspaces/#{workspace.id}/impersonate", headers: auth_headers_for(admin)
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  def impersonation_headers
    { "Authorization" => "Bearer #{impersonate.fetch("token")}" }
  end

  def claims(token)
    Warden::JWTAuth::TokenDecoder.new.call(token)
  end

  it "issues a token that lasts one hour and names the admin" do
    freeze_time do
      body = impersonate
      payload = claims(body.fetch("token"))

      expect(payload).to include("sub" => target.id, "scp" => "user", "impersonated_by" => admin.id)
      expect(payload["exp"] - Time.current.to_i).to eq(3600)
      expect(Time.iso8601(body.fetch("expires_at")).to_i).to eq(payload["exp"])
      expect(body["impersonation"]).to be(true)
    end
  end

  it "signs in as the target until the hour is up" do
    headers = impersonation_headers

    get "/v1/profile", headers: headers
    expect(response.parsed_body.dig("data", "id")).to eq(target.id)

    travel 61.minutes
    get "/v1/profile", headers: headers
    expect(response).to have_http_status(:unauthorized)
  end

  it "records the token it issued" do
    token = impersonate.fetch("token")

    expect(AdminAuditLog.where(action: "impersonate").last.metadata)
      .to include("token_jti" => claims(token)["jti"], "target_user_id" => target.id)
  end

  {
    "creating an API key" => ->(_) { [:post, "/v1/profile/api_keys", { api_key: { name: "x" } }] },
    "revoking an API key" => ->(s) { [:delete, "/v1/profile/api_keys/#{s.api_key.id}", {}] },
    "deleting the account" => ->(_) { [:delete, "/v1/profile", { current_password: "password123!" }] },
    "asking for a password reset" => ->(s) { [:post, "/v1/auth/password", { user: { email: s.target.email } }] },
    "setting a password" => ->(_) { [:put, "/v1/auth/password", { user: { password: "new-password-1!" } }] },
    "starting checkout" => ->(s) { [:post, "/v1/workspaces/#{s.workspace.slug}/billing/checkout", {}] },
    "opening the billing portal" => ->(s) { [:post, "/v1/workspaces/#{s.workspace.slug}/billing/portal", {}] },
    "starting a trial" => ->(s) { [:post, "/v1/workspaces/#{s.workspace.slug}/billing/trial", {}] }
  }.each do |action, request|
    it "refuses #{action}" do
      headers = impersonation_headers
      verb, path, params = request.call(self)

      send(verb, path, params: params, headers: headers, as: :json)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig("error", "code")).to eq("IMPERSONATION_RESTRICTED")
      expect(User.exists?(target.id)).to be(true)
    end
  end

  it "refuses changing superadmin status when the target is a superadmin" do
    target.update!(superadmin: true)
    other = create(:user)
    headers = impersonation_headers

    post "/v1/admin/users/#{other.id}/toggle_superadmin", headers: headers

    expect(response.parsed_body.dig("error", "code")).to eq("IMPERSONATION_RESTRICTED")
    expect(other.reload.superadmin).to be(false)
  end

  it "leaves an ordinary sign-in alone" do
    post "/v1/auth/password", params: { user: { email: target.email } }, headers: auth_headers_for(target), as: :json

    expect(response).to have_http_status(:ok)
  end
end
