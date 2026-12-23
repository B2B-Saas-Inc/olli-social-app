# frozen_string_literal: true

require "rails_helper"

# Google sign-in ends on a redirect to the web app. The redirect carries a
# short-lived, single-use code, which the web app POSTs to /v1/auth/exchange for
# the JWT, so the JWT is never part of a URL.
RSpec.describe "Google sign-in code exchange", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # The test environment's cache stores nothing; production uses Solid Cache.
  #
  # Expiry is queued as a job rather than run on Solid Cache's own thread.
  # After each request Rails hands this example's connection, open transaction
  # and all, back to the pool. An expiry thread that took it then left the
  # next request on a fresh connection, which could not see the code the
  # callback had just stored, and the exchange answered 401.
  let(:cache) { SolidCache::Store.new(namespace: "test", expiry_method: :job) }

  let(:google) do
    OmniAuth::AuthHash.new(provider: "google_oauth2", uid: "google-1",
                           info: { email: "grace@example.com", name: "Grace" },
                           credentials: { token: "google-access-token" })
  end

  before do
    # Rack::Attack keeps whatever Rails.cache is the first time it is used.
    # Make that happen before the stub, so it never keeps this example's store.
    Rack::Attack.cache
    allow(Rails).to receive(:cache).and_return(cache)
  end

  around do |example|
    OmniAuth.config.mock_auth[:google_oauth2] = google
    example.run
  ensure
    OmniAuth.config.mock_auth[:google_oauth2] = nil
  end

  def sign_in_with_google
    get "/v1/auth/google_oauth2/callback"
    URI.parse(response.location)
  end

  def redirect_params
    Rack::Utils.parse_query(sign_in_with_google.query)
  end

  def exchange(code)
    post "/v1/auth/exchange", params: { code: code }, as: :json
  end

  def grace
    User.find_by!(email: "grace@example.com")
  end

  describe "the redirect back to the web app" do
    it "carries a code and no JWT" do
      location = sign_in_with_google

      expect(response).to have_http_status(:found)
      expect(location.path).to eq("/auth/callback")
      expect(Rack::Utils.parse_query(location.query).keys).to eq(["code"])
      expect(response.location).not_to match(/eyJ[\w-]+\./)
    end

    it "carries a different code each time" do
      expect(redirect_params["code"]).not_to eq(redirect_params["code"])
    end

    it "carries no code for a disabled account" do
      create(:user, email: "grace@example.com", disabled_at: Time.current)

      expect(redirect_params).to eq("error" => "account_suspended")
    end
  end

  describe "a sign-in that began in the mobile app" do
    # The app opens the sign-in with its own callback as ?origin=; OmniAuth
    # keeps it in the session through the trip to Google.
    def sign_in_from(origin)
      get "/v1/auth/google_oauth2", params: { origin: origin }
      follow_redirect!
      URI.parse(response.location)
    end

    it "goes back to the app with the code" do
      location = sign_in_from("ollisocial://auth/callback")

      expect(response).to have_http_status(:found)
      expect(location.scheme).to eq("ollisocial")
      expect("#{location.host}#{location.path}").to eq("auth/callback")
      expect(Rack::Utils.parse_query(location.query).keys).to eq(["code"])
    end

    it "gives a code the exchange accepts" do
      code = Rack::Utils.parse_query(sign_in_from("ollisocial://auth/callback").query)["code"]

      exchange(code)

      expect(response).to have_http_status(:ok)
    end

    it "tells the app a disabled account was refused" do
      create(:user, email: "grace@example.com", disabled_at: Time.current)

      location = sign_in_from("ollisocial://auth/callback")

      expect(location.scheme).to eq("ollisocial")
      expect(Rack::Utils.parse_query(location.query)).to eq("error" => "account_suspended")
    end

    it "goes back to the staging site when it began there" do
      location = sign_in_from("https://staging.ollisocial.com/auth/callback")

      expect("#{location.scheme}://#{location.host}#{location.path}").to eq("https://staging.ollisocial.com/auth/callback")
      expect(Rack::Utils.parse_query(location.query).keys).to eq(["code"])
    end

    it "sends any other origin to the web app, never the code elsewhere" do
      ["https://evil.example/steal", "ollisocial://auth/callback.evil", "ollisocial://elsewhere",
       "https://staging.ollisocial.com.evil.example/auth/callback", "http://staging.ollisocial.com/auth/callback",
       "https://app.ollisocial.com/login"].each do |origin|
        location = sign_in_from(origin)

        expect(location.host).to eq(URI.parse(ENV.fetch("FRONTEND_URL", "http://localhost:3001")).host)
        expect(location.path).to eq("/auth/callback")
      end
    end
  end

  describe "POST /v1/auth/exchange" do
    it "trades the code for a JWT that signs the user in" do
      exchange(redirect_params["code"])

      expect(response).to have_http_status(:ok)
      token = response.parsed_body.dig("data", "token")

      get "/v1/profile", headers: { "Authorization" => "Bearer #{token}" }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "id")).to eq(grace.id)
    end

    it "works once" do
      code = redirect_params["code"]
      exchange(code)

      exchange(code)

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).not_to have_key("data")
    end

    it "refuses a code another request claimed between the read and the delete" do
      code = redirect_params["code"]
      allow(cache).to receive(:read).and_wrap_original do |read, *args|
        read.call(*args).tap { cache.delete(*args) }
      end

      exchange(code)

      expect(response).to have_http_status(:unauthorized)
    end

    it "accepts the code just inside 60 seconds" do
      code = redirect_params["code"]

      travel(59.seconds) { exchange(code) }

      expect(response).to have_http_status(:ok)
    end

    it "refuses the code after 60 seconds" do
      code = redirect_params["code"]

      travel(61.seconds) { exchange(code) }

      expect(response).to have_http_status(:unauthorized)
    end

    it "refuses an unknown code" do
      exchange("not-a-code")

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body.dig("error", "code")).to eq("unauthorized")
    end

    it "answers 400 without a code" do
      post "/v1/auth/exchange", params: {}, as: :json

      expect(response).to have_http_status(:bad_request)
    end

    it "refuses a code that is not a string" do
      exchange(["not-a-code"])

      expect(response).to have_http_status(:unauthorized)
    end

    it "refuses an account disabled after the redirect" do
      code = redirect_params["code"]
      grace.update!(disabled_at: Time.current)

      exchange(code)

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body.dig("error", "code")).to eq("account_suspended")
    end

    it "refuses a code whose account has since been deleted" do
      code = redirect_params["code"]
      grace.destroy!

      exchange(code)

      expect(response).to have_http_status(:unauthorized)
    end

    it "does not keep the code itself in the cache" do
      code = redirect_params["code"]

      expect(SolidCache::Entry.pluck(:key).join).not_to include(code)
    end
  end
end
