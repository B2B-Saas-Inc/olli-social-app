# frozen_string_literal: true

require "rails_helper"

RSpec.describe "User Registration", type: :request do
  before do
    allow(PosthogService).to receive(:identify)
    allow(PosthogService).to receive(:track_signup)
    allow(PosthogService).to receive(:capture)
  end

  describe "POST /v1/auth/sign_up" do
    context "with valid parameters" do
      let(:valid_params) do
        {
          user: {
            email: "newuser@example.com",
            password: "SecurePass123!",
            password_confirmation: "SecurePass123!",
            display_name: "New User"
          }
        }
      end

      it "creates a new user and returns 201" do
        expect {
          post "/v1/auth/sign_up", params: valid_params, as: :json
        }.to change(User, :count).by(1)

        expect(response).to have_http_status(:created)

        body = JSON.parse(response.body)
        expect(body["data"]["attributes"]["email"]).to eq("newuser@example.com")
        expect(body["data"]["attributes"]["display_name"]).to eq("New User")
        expect(body["message"]).to include("Account created")
      end

      it "tracks signup with PostHog" do
        expect(PosthogService).to receive(:track_signup)

        post "/v1/auth/sign_up", params: valid_params, as: :json
      end
    end

    context "with duplicate email" do
      it "returns 422 with error details" do
        create(:user, email: "taken@example.com")

        post "/v1/auth/sign_up", params: {
          user: {
            email: "taken@example.com",
            password: "SecurePass123!",
            password_confirmation: "SecurePass123!"
          }
        }, as: :json

        expect(response).to have_http_status(:unprocessable_entity)

        body = JSON.parse(response.body)
        expect(body["error"]["details"]).to include(a_string_matching(/email/i))
      end
    end

    context "with missing password" do
      it "returns 422" do
        post "/v1/auth/sign_up", params: {
          user: { email: "test@example.com", password: "" }
        }, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    context "with password too short" do
      it "returns 422 with validation errors" do
        post "/v1/auth/sign_up", params: {
          user: {
            email: "test@example.com",
            password: "short",
            password_confirmation: "short"
          }
        }, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        body = JSON.parse(response.body)
        expect(body["error"]["details"]).to include(a_string_matching(/password/i))
      end
    end
  end
end
