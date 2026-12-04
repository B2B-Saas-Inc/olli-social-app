# frozen_string_literal: true

require "rails_helper"

# Signing out revokes the token that was presented. Devise 5 passes
# respond_to_on_destroy a keyword the override did not take, so sign-out raised,
# the revocation middleware never ran, and the token stayed good for 24 hours.
RSpec.describe "Sign-out", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, password: "password123!") }

  # The web client holds the JWT only: its requests are cross-origin and send no
  # cookies, so the session cookie that sign-in also sets is dropped here.
  def sign_in_token
    post "/v1/auth/sign_in", params: { user: { email: user.email, password: "password123!" } }, as: :json
    expect(response).to have_http_status(:ok)
    token = response.headers.fetch("Authorization").delete_prefix("Bearer ")
    reset!
    token
  end

  def bearer(token)
    { "Authorization" => "Bearer #{token}", "Accept" => "application/json" }
  end

  def sign_out(headers = { "Accept" => "application/json" })
    delete "/v1/auth/sign_out", headers: headers
  end

  def claims(token)
    Warden::JWTAuth::TokenDecoder.new.call(token)
  end

  def expect_signed_out
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("message" => "Signed out successfully.")
  end

  def profile_status(token)
    get "/v1/profile", headers: bearer(token)
    response.status
  end

  it "answers success and puts the token on the denylist" do
    token = sign_in_token

    expect { sign_out(bearer(token)) }.to change(JwtDenylist, :count).by(1)

    expect_signed_out
    payload = claims(token)
    expect(JwtDenylist.find_by!(jti: payload["jti"]).exp).to eq(Time.zone.at(payload["exp"]))
  end

  it "refuses the token afterwards" do
    token = sign_in_token
    expect(profile_status(token)).to eq(200)

    sign_out(bearer(token))

    expect(profile_status(token)).to eq(401)
  end

  it "leaves the user's other tokens signed in" do
    kept = sign_in_token
    token = sign_in_token

    sign_out(bearer(token))

    expect(profile_status(kept)).to eq(200)
  end

  # A client that keeps cookies sends the session cookie too, which takes Devise
  # through its other call to respond_to_on_destroy.
  it "revokes the token of a client that also sends the session cookie" do
    post "/v1/auth/sign_in", params: { user: { email: user.email, password: "password123!" } }, as: :json
    token = response.headers.fetch("Authorization").delete_prefix("Bearer ")

    sign_out(bearer(token))

    expect_signed_out
    reset!
    expect(profile_status(token)).to eq(401)
  end

  # As the web client sends it: JSON, from another origin.
  it "answers the web client's request with success" do
    token = sign_in_token

    sign_out(bearer(token).merge("Content-Type" => "application/json",
                                 "Accept" => "application/json",
                                 "Origin" => "https://app.ollisocial.com"))

    expect_signed_out
    expect(JwtDenylist.count).to eq(1)
  end

  it "answers success without a token, and revokes nothing" do
    expect { sign_out }.not_to change(JwtDenylist, :count)

    expect_signed_out
  end

  it "answers success for a token that is already revoked" do
    token = sign_in_token
    sign_out(bearer(token))

    expect { sign_out(bearer(token)) }.not_to change(JwtDenylist, :count)

    expect_signed_out
    expect(profile_status(token)).to eq(401)
  end

  it "answers success for an expired token, and stores nothing" do
    token = sign_in_token

    travel 25.hours

    expect { sign_out(bearer(token)) }.not_to change(JwtDenylist, :count)
    expect_signed_out
  end

  {
    "not a JWT" => -> { "not-a-token" },
    "signed with another key" => lambda {
      JWT.encode({ sub: user.id, scp: "user", jti: SecureRandom.uuid, exp: 1.hour.from_now.to_i },
                 "another key, long enough for HS256 to accept it", "HS256")
    },
    "an API key" => -> { ApiKey.generate_for(user, name: "kept")[:token] }
  }.each do |description, build|
    it "answers success for a bearer token that is #{description}, and stores nothing" do
      token = instance_exec(&build)

      expect { sign_out(bearer(token)) }.not_to change(JwtDenylist, :count)

      expect_signed_out
    end
  end
end
