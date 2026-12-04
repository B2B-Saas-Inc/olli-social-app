# frozen_string_literal: true

require "rails_helper"

# The API is authenticated by a bearer token or an API key. A cookie must not
# authenticate it: signing out revokes the token and the token expires, but
# neither reaches a copy of a cookie.
RSpec.describe "Cookie authentication", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, password: "password123!") }

  # Signs in and leaves whatever cookies the response set in the jar.
  def sign_in_keeping_cookies(account = user, **extra)
    post "/v1/auth/sign_in",
         params: { user: { email: account.email, password: "password123!" }.merge(extra) },
         as: :json
    expect(response).to have_http_status(:ok)
    response.headers.fetch("Authorization").delete_prefix("Bearer ")
  end

  def bearer(token)
    { "Authorization" => "Bearer #{token}", "Accept" => "application/json" }
  end

  # Starts a new client that holds these cookies and nothing else.
  def with_only(copied)
    reset!
    copied.each { |name, value| cookies[name] = value }
  end

  def profile_status(headers = { "Accept" => "application/json" })
    get "/v1/profile", headers: headers
    response.status
  end

  # A cookie jar like the application's, to write cookies sign-in no longer does.
  def server_cookie_jar
    env = Rails.application.env_config.merge(Rack::MockRequest.env_for("/"))
    ActionDispatch::Request.new(env).cookie_jar
  end

  # A session cookie as sign-in used to issue it, with the user written into it.
  def session_cookie_naming(account)
    jar = server_cookie_jar
    jar.encrypted["_olli_session"] = {
      value: { "session_id" => SecureRandom.hex(16),
               "warden.user.user.key" => User.serialize_into_session(account) }
    }
    { "_olli_session" => jar["_olli_session"] }
  end

  # A remember-me cookie as sign-in used to issue it to a caller asking for one.
  def remember_cookie_naming(account)
    account.update_column(:remember_created_at, 1.minute.ago)
    jar = server_cookie_jar
    jar.signed["remember_user_token"] = [account.to_key, account.authenticatable_salt, Time.now.utc.to_f.to_s]
    { "remember_user_token" => jar["remember_user_token"] }
  end

  describe "with the cookies a sign-in sets" do
    it "does not authenticate" do
      sign_in_keeping_cookies

      expect(profile_status).to eq(401)
    end

    it "does not authenticate a copy after a sign-out that sent them" do
      token = sign_in_keeping_cookies
      copied = cookies.to_hash

      delete "/v1/auth/sign_out", headers: bearer(token)

      with_only(copied)
      expect(profile_status).to eq(401)
    end

    it "does not authenticate a copy after a sign-out that sent the token only" do
      token = sign_in_keeping_cookies
      copied = cookies.to_hash

      reset!
      delete "/v1/auth/sign_out", headers: bearer(token)

      with_only(copied)
      expect(profile_status).to eq(401)
    end

    it "does not authenticate a copy once the token has expired" do
      sign_in_keeping_cookies
      copied = cookies.to_hash

      travel 25.hours

      with_only(copied)
      expect(profile_status).to eq(401)
    end

    # A client that keeps cookies, as the mobile app's HTTP stack does, sends
    # them along with its token.
    it "does not keep a revoked token working" do
      token = sign_in_keeping_cookies
      copied = cookies.to_hash
      reset!
      delete "/v1/auth/sign_out", headers: bearer(token)

      with_only(copied)

      expect(profile_status(bearer(token))).to eq(401)
    end

    it "does not keep an expired token working" do
      token = sign_in_keeping_cookies

      travel 25.hours

      expect(profile_status(bearer(token))).to eq(401)
    end

    it "sets no remember-me cookie, even when one is asked for" do
      token = sign_in_keeping_cookies(remember_me: "1")
      copied = cookies.to_hash
      expect(copied).not_to have_key("remember_user_token")

      reset!
      delete "/v1/auth/sign_out", headers: bearer(token)
      travel 25.hours

      with_only(copied)
      expect(profile_status).to eq(401)
    end
  end

  describe "with a cookie issued before sign-in stopped writing one" do
    it "does not authenticate with a session cookie" do
      with_only(session_cookie_naming(user))

      expect(profile_status).to eq(401)
    end

    it "does not authenticate with a remember-me cookie" do
      with_only(remember_cookie_naming(user))

      expect(profile_status).to eq(401)
    end

    it "answers for the user of the bearer token, not of the cookie" do
      other = create(:user, password: "password123!")
      token = sign_in_keeping_cookies

      with_only(session_cookie_naming(other))

      expect(profile_status(bearer(token))).to eq(200)
      expect(response.parsed_body.dig("data", "attributes", "email")).to eq(user.email)
    end

    it "signs in again with the old cookie still in the jar" do
      with_only(session_cookie_naming(user))

      token = sign_in_keeping_cookies

      expect(profile_status(bearer(token))).to eq(200)
    end
  end
end
