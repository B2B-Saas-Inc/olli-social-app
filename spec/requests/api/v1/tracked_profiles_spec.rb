# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::TrackedProfiles", type: :request do
  include_context "with every module on"

  include ActiveJob::TestHelper

  let(:workspace) { create(:workspace) }
  let(:headers) { auth_headers_for(workspace.owner) }

  describe "POST /v1/workspaces/:workspace_id/tracked_profiles" do
    it "creates a profile that carries an email address, without emailing it" do
      params = {
        tracked_profile: {
          profile_type: "vip", display_name: "Vee", metadata: { email: "vee@example.com" }
        }
      }

      expect do
        post "/v1/workspaces/#{workspace.slug}/tracked_profiles", params: params, headers: headers, as: :json
      end.not_to have_enqueued_mail

      expect(response).to have_http_status(:created)
      expect(workspace.tracked_profiles.sole.metadata).to eq("email" => "vee@example.com")
    end
  end
end
