# frozen_string_literal: true

require "rails_helper"

# bcrypt raises on a null byte, so such a password has to be refused before it
# gets there. Sign-in is covered with the other failed sign-ins.
RSpec.describe "Setting a password with a null byte", type: :request do
  let(:password) { "abcdefgh\u0000x" }

  def refusal(message)
    { "error" => { "code" => "unprocessable_entity", "message" => message,
                   "details" => ["Password cannot contain null bytes"] } }
  end

  describe "POST /v1/auth/sign_up" do
    it "refuses it and creates no account" do
      attributes = { email: "new@example.com", password: password, password_confirmation: password }

      expect { post "/v1/auth/sign_up", params: { user: attributes }, as: :json }.not_to change(User, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq(refusal("Registration failed."))
    end
  end

  describe "PUT /v1/auth/password" do
    let(:user) { create(:user, password: "password123!") }
    let(:token) { user.send_reset_password_instructions }

    def reset_password(new_password)
      attributes = { reset_password_token: token, password: new_password, password_confirmation: new_password }
      put "/v1/auth/password", params: { user: attributes }, as: :json
    end

    it "refuses it and keeps the old password" do
      expect { reset_password(password) }.not_to(change { user.reload.encrypted_password })
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq(refusal("Password reset failed."))
    end

    it "leaves the emailed link usable" do
      reset_password(password)
      reset_password("a-new-password")

      expect(response).to have_http_status(:ok)
      expect(user.reload.valid_password?("a-new-password")).to be(true)
    end
  end
end
