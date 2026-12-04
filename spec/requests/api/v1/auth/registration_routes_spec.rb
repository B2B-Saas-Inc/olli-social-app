# frozen_string_literal: true

require "rails_helper"

# Devise draws account update, account deletion and form routes alongside
# sign-up. This API leaves them out: /v1/profile edits and deletes accounts.
RSpec.describe "Registration routes", type: :request do
  let!(:user) { create(:user, display_name: "Ada") }
  let(:api_key) { ApiKey.generate_for(user, name: "Test Key")[:token] }

  it "draws sign-up and no other registration route" do
    routes = Rails.application.routes.routes.filter_map do |route|
      next unless route.defaults[:controller] == "api/v1/auth/registrations"

      [route.verb, route.path.spec.to_s, route.defaults[:action]]
    end

    expect(routes).to eq([["POST", "/v1/auth/sign_up(.:format)", "create"]])
  end

  {
    "nobody" => -> { {} },
    "a signed-in user" => -> { auth_headers_for(user) },
    "an API key" => -> { { "X-API-Key" => api_key } }
  }.each do |caller_name, credentials|
    context "when called by #{caller_name}" do
      let(:headers) { instance_exec(&credentials) }
      let(:changes) do
        { user: { email: "mallory@example.com", password: "another-password1!",
                  password_confirmation: "another-password1!", current_password: "password123!" } }
      end

      %i[put patch].each do |verb|
        it "does not change the account on #{verb.upcase} /v1/auth/sign_up" do
          expect { public_send(verb, "/v1/auth/sign_up", params: changes, headers: headers, as: :json) }
            .not_to(change { user.reload.attributes.slice("email", "unconfirmed_email", "encrypted_password") })

          expect(response).to have_http_status(:not_found)
        end
      end

      it "does not delete the account on DELETE /v1/auth/sign_up" do
        expect { delete "/v1/auth/sign_up", headers: headers }.not_to change(User, :count)

        expect(response).to have_http_status(:not_found)
      end

      %w[edit cancel sign_up].each do |form|
        it "has no GET /v1/auth/sign_up/#{form}" do
          get "/v1/auth/sign_up/#{form}", headers: headers

          expect(response).to have_http_status(:not_found)
        end
      end
    end
  end

  # What a signed-in caller uses instead.
  describe "/v1/profile" do
    it "edits the profile" do
      patch "/v1/profile", params: { user: { display_name: "Grace" } }, headers: auth_headers_for(user), as: :json

      expect(response).to have_http_status(:ok)
      expect(user.reload.display_name).to eq("Grace")
    end

    it "does not take a new email or password" do
      changes = { user: { display_name: "Grace", email: "mallory@example.com", password: "another-password1!" } }

      expect { patch "/v1/profile", params: changes, headers: auth_headers_for(user), as: :json }
        .not_to(change { user.reload.attributes.slice("email", "unconfirmed_email", "encrypted_password") })
    end

    it "deletes the account" do
      confirmation = { current_password: "password123!" }

      expect { delete "/v1/profile", params: confirmation, headers: auth_headers_for(user), as: :json }
        .to change(User, :count).by(-1)

      expect(response).to have_http_status(:ok)
    end

    it "refuses a disabled user" do
      user.update!(disabled_at: Time.current)

      expect { delete "/v1/profile", headers: auth_headers_for(user) }.not_to change(User, :count)

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
