# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Account deletion", type: :request do
  include ActiveJob::TestHelper

  let!(:user) { create(:user, password: password) }
  let(:password) { "password123!" }
  let(:api_key) { ApiKey.generate_for(user, name: "Test Key")[:token] }
  let(:error) { response.parsed_body["error"] }

  def delete_account(headers: auth_headers_for(user), params: { current_password: password })
    delete "/v1/profile", params: params, headers: headers, as: :json
  end

  describe "DELETE /v1/profile" do
    it "deletes the account of a signed-in user who gives their password" do
      expect { delete_account }.to change(User, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(User.exists?(user.id)).to be(false)
    end

    it "deletes a member of someone else's workspace and leaves the workspace" do
      workspace = create(:workspace)
      create(:workspace_membership, user: user, workspace: workspace)

      delete_account

      expect(response).to have_http_status(:ok)
      expect(User.exists?(user.id)).to be(false)
      expect(Workspace.exists?(workspace.id)).to be(true)
    end

    it "refuses a caller who is not signed in" do
      expect { delete_account(headers: {}) }.not_to change(User, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    context "with an API key" do
      {
        "in X-API-Key" => -> { { "X-API-Key" => api_key } },
        "as a bearer token" => -> { { "Authorization" => "Bearer #{api_key}" } },
        "alongside a session token" => -> { auth_headers_for(user).merge("X-API-Key" => api_key) }
      }.each do |placement, credentials|
        it "refuses a key sent #{placement}, even with the password" do
          headers = instance_exec(&credentials)

          expect { delete_account(headers: headers) }.not_to change(User, :count)

          expect(response).to have_http_status(:forbidden)
          expect(error["code"]).to eq("API_KEY_NOT_ALLOWED")
        end
      end
    end

    context "without the current password" do
      {
        "none" => {},
        "an empty one" => { current_password: "" },
        "a wrong one" => { current_password: "not-the-password" },
        "a list" => { current_password: ["password123!"] },
        "an object" => { current_password: { value: "password123!" } },
        "a number" => { current_password: 12_345_678 }
      }.each do |description, params|
        it "keeps the account when given #{description}" do
          expect { delete_account(params: params) }.not_to change(User, :count)

          # Not a 401, which the web app answers by signing the user out.
          expect(response).to have_http_status(:unprocessable_content)
          expect(error["code"]).to eq("INVALID_CURRENT_PASSWORD")
        end
      end

      # RejectNullBytes answers this one before the controller does.
      it "keeps the account when given one with a null byte" do
        expect { delete_account(params: { current_password: "password123!\u0000" }) }.not_to change(User, :count)

        expect(response).to have_http_status(:bad_request)
        expect(error["code"]).to eq("BAD_REQUEST")
      end
    end

    context "when the user owns workspaces" do
      let!(:workspace) { create(:workspace, owner: user, name: "Acme") }

      before do
        create(:workspace, owner: user, name: "Beta")
        ApiKey.generate_for(user, name: "Kept")
      end

      it "answers with the workspaces in the way" do
        delete_account

        expect(response).to have_http_status(:unprocessable_content)
        expect(error).to eq(
          "code" => "OWNS_WORKSPACES",
          "message" => "Delete the workspaces you own before deleting your account.",
          "details" => { "owned_workspaces" => %w[Acme Beta] }
        )
      end

      it "leaves the account and everything on it intact" do
        expect { delete_account }
          .not_to(change { [User.count, Workspace.count, WorkspaceMembership.count, ApiKey.count] })

        expect(user.reload.owned_workspaces).to include(workspace)
      end

      it "deletes the account once they are deleted" do
        user.owned_workspaces.each do |owned|
          delete "/v1/workspaces/#{owned.id}", headers: auth_headers_for(user)
          expect(response).to have_http_status(:ok)
        end

        delete_account

        expect(response).to have_http_status(:ok)
        expect(User.exists?(user.id)).to be(false)
      end
    end

    # Google sign-up gives the account a random password nobody is told.
    context "when the user signed up with Google" do
      let(:google) do
        OmniAuth::AuthHash.new(provider: "google_oauth2", uid: "google-1",
                               info: { email: "grace@example.com", name: "Grace" },
                               credentials: { token: "google-access-token" })
      end

      around do |example|
        OmniAuth.config.mock_auth[:google_oauth2] = google
        example.run
      ensure
        OmniAuth.config.mock_auth[:google_oauth2] = nil
      end

      it "can delete the account after setting a password by reset email" do
        get "/v1/auth/google_oauth2/callback"
        grace = User.find_by!(email: "grace@example.com")
        ActionMailer::Base.deliveries.clear

        perform_enqueued_jobs do
          post "/v1/auth/password", params: { user: { email: grace.email } }, as: :json
        end
        token = ActionMailer::Base.deliveries.last.text_part.decoded[/token=([\w-]+)/, 1]
        put "/v1/auth/password",
            params: { user: { reset_password_token: token, password: "chosen-password1!",
                              password_confirmation: "chosen-password1!" } },
            as: :json

        delete_account(headers: auth_headers_for(grace.reload), params: { current_password: "chosen-password1!" })

        expect(response).to have_http_status(:ok)
        expect(User.exists?(grace.id)).to be(false)
      end
    end
  end
end
