# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Authentication Sessions", type: :request do
  describe "POST /v1/auth/sign_in" do
    let(:user) { create(:user, email: "test@example.com", password: "password123!") }

    before do
      # Stub PosthogService calls to prevent external HTTP requests
      allow(PosthogService).to receive(:identify)
      allow(PosthogService).to receive(:capture)
    end

    context "with valid credentials" do
      it "returns 200 and user data with JWT token" do
        post "/v1/auth/sign_in", params: {
          user: { email: user.email, password: "password123!" }
        }, as: :json

        expect(response).to have_http_status(:ok)

        body = JSON.parse(response.body)
        expect(body["data"]["attributes"]["email"]).to eq("test@example.com")
        expect(body["message"]).to eq("Signed in successfully.")

        # JWT token should be in the Authorization header
        expect(response.headers["Authorization"]).to be_present
      end

      it "tracks sign-in with PostHog" do
        expect(PosthogService).to receive(:capture).with(
          hash_including(event: "user_signed_in")
        )

        post "/v1/auth/sign_in", params: {
          user: { email: user.email, password: "password123!" }
        }, as: :json
      end
    end

    context "with invalid credentials" do
      it "returns 401 for wrong password" do
        post "/v1/auth/sign_in", params: {
          user: { email: user.email, password: "wrongpassword" }
        }, as: :json

        expect(response).to have_http_status(:unauthorized)
        body = JSON.parse(response.body)
        expect(body["error"]).to be_present
      end

      it "returns 401 for nonexistent email" do
        post "/v1/auth/sign_in", params: {
          user: { email: "nonexistent@example.com", password: "password123!" }
        }, as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context "with unconfirmed account" do
      let(:unconfirmed_user) { create(:user, confirmed_at: nil) }

      it "returns 401" do
        post "/v1/auth/sign_in", params: {
          user: { email: unconfirmed_user.email, password: "password123!" }
        }, as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "DELETE /v1/auth/sign_out" do
    let(:user) { create(:user) }

    before do
      allow(PosthogService).to receive(:identify)
      allow(PosthogService).to receive(:capture)
    end

    context "with valid session" do
      it "returns 200 and signs out" do
        delete "/v1/auth/sign_out", headers: auth_headers_for(user), as: :json

        expect(response).to have_http_status(:ok)
        body = JSON.parse(response.body)
        expect(body["message"]).to eq("Signed out successfully.")
      end
    end

    context "without authorization header" do
      it "returns 401" do
        delete "/v1/auth/sign_out", as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
