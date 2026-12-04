# frozen_string_literal: true

require "rails_helper"

# Every request here makes Devise call AuthMailer, which it does with
# (record, token, opts).
RSpec.describe "Devise auth emails", type: :request do
  let(:deliveries) { ActionMailer::Base.deliveries }

  before { deliveries.clear }

  # Saved without sending the on-create email, so each example exercises
  # only the endpoint under test.
  def unconfirmed_user
    build(:user, confirmed_at: nil).tap do |user|
      user.skip_confirmation_notification!
      user.save!
    end
  end

  def token_from(mail)
    mail.text_part.decoded[/token=([\w-]+)/, 1]
  end

  def sign_in_status(email, password)
    post "/v1/auth/sign_in", params: { user: { email: email, password: password } }, as: :json
    response.status
  end

  describe "POST /v1/auth/sign_up" do
    let(:params) do
      { user: { email: "new@example.com", password: "password123!", password_confirmation: "password123!" } }
    end

    it "creates the account and emails a working confirmation token" do
      post "/v1/auth/sign_up", params: params, as: :json

      expect(response).to have_http_status(:created)
      expect(deliveries.map(&:to)).to eq([["new@example.com"]])

      token = token_from(deliveries.last)
      expect(sign_in_status("new@example.com", "password123!")).to eq(401)

      get "/v1/auth/confirmation", params: { confirmation_token: token }
      expect(User.find_by!(email: "new@example.com")).to be_confirmed
      expect(sign_in_status("new@example.com", "password123!")).to eq(200)
    end
  end

  # The web app calls this with XHR, which would follow a redirect and report
  # its result instead of the confirmation's.
  describe "GET /v1/auth/confirmation" do
    let(:user) { unconfirmed_user }
    let(:json) { { "Accept" => "application/json" } }

    it "confirms the account and answers with JSON, not a redirect" do
      get "/v1/auth/confirmation", params: { confirmation_token: user.confirmation_token }, headers: json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("message" => "Email confirmed.")
      expect(user.reload).to be_confirmed
    end

    it "rejects an unknown token" do
      get "/v1/auth/confirmation", params: { confirmation_token: "unknown" }, headers: json

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "POST /v1/auth/confirmation" do
    let(:user) { unconfirmed_user }

    it "resends the confirmation email" do
      post "/v1/auth/confirmation", params: { user: { email: user.email } }, as: :json

      expect(response).to have_http_status(:ok)
      expect(deliveries.map(&:to)).to eq([[user.email]])
      expect(deliveries.last.subject).to eq("Confirm your olli account")
    end
  end

  describe "POST /v1/auth/password" do
    let(:user) { create(:user) }
    let(:new_password) { { password: "changed456!", password_confirmation: "changed456!" } }

    it "emails a working reset token" do
      post "/v1/auth/password", params: { user: { email: user.email } }, as: :json

      expect(response).to have_http_status(:ok)
      expect(deliveries.map(&:to)).to eq([[user.email]])

      reset = new_password.merge(reset_password_token: token_from(deliveries.last))
      put "/v1/auth/password", params: { user: reset }, as: :json
      expect(user.reload.valid_password?("changed456!")).to be true
    end
  end

  describe "superadmin actions" do
    let(:admin) { create(:user, :superadmin) }
    let(:user) { create(:user, email: "old@example.com") }

    it "emails reset instructions to the user" do
      post "/v1/admin/users/#{user.id}/reset_password", headers: auth_headers_for(admin)

      expect(response).to have_http_status(:ok)
      expect(deliveries.map(&:to)).to eq([["old@example.com"]])
      expect(deliveries.last.subject).to eq("Reset your olli password")
    end

    it "sends reconfirmation to the new address, not the current one" do
      patch "/v1/admin/users/#{user.id}",
            params: { user: { email: "new@example.com" } },
            headers: auth_headers_for(admin), as: :json

      expect(response).to have_http_status(:ok)
      expect(deliveries.map(&:to)).to eq([["new@example.com"]])
      expect(user.reload).to have_attributes(email: "old@example.com", unconfirmed_email: "new@example.com")
    end
  end
end
