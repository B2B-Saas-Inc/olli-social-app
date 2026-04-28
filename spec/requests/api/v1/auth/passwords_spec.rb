# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Password Reset", type: :request do
  describe "POST /v1/auth/password (request reset)" do
    let(:user) { create(:user, email: "reset@example.com") }

    context "with valid email" do
      it "returns 200 and sends reset instructions" do
        post "/v1/auth/password", params: {
          user: { email: user.email }
        }, as: :json

        expect(response).to have_http_status(:ok)
        body = JSON.parse(response.body)
        expect(body["message"]).to include("Password reset instructions")
      end
    end

    context "with nonexistent email" do
      it "returns 422 (Devise default behavior)" do
        post "/v1/auth/password", params: {
          user: { email: "nonexistent@example.com" }
        }, as: :json

        # Devise returns unprocessable_entity when email is not found
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    context "with blank email" do
      it "returns 422" do
        post "/v1/auth/password", params: {
          user: { email: "" }
        }, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe "PUT /v1/auth/password (confirm reset)" do
    let(:user) { create(:user) }
    let(:reset_token) { user.send_reset_password_instructions }

    context "with valid reset token and new password" do
      it "returns 200 and resets the password" do
        put "/v1/auth/password", params: {
          user: {
            reset_password_token: reset_token,
            password: "NewSecurePass123!",
            password_confirmation: "NewSecurePass123!"
          }
        }, as: :json

        expect(response).to have_http_status(:ok)
        body = JSON.parse(response.body)
        expect(body["message"]).to include("Password has been reset")
      end
    end

    context "with invalid reset token" do
      it "returns 422" do
        put "/v1/auth/password", params: {
          user: {
            reset_password_token: "invalid_token",
            password: "NewSecurePass123!",
            password_confirmation: "NewSecurePass123!"
          }
        }, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    context "with mismatched password confirmation" do
      it "returns 422" do
        put "/v1/auth/password", params: {
          user: {
            reset_password_token: reset_token,
            password: "NewSecurePass123!",
            password_confirmation: "DifferentPass!"
          }
        }, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end
end
