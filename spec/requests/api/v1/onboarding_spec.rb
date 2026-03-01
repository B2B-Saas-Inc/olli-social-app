# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Onboarding", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }

  describe "GET /api/v1/workspaces/:workspace_id/onboarding" do
    context "when the user is an invited member with no pre-existing onboarding state" do
      let(:member) { create(:user) }

      before do
        create(:workspace_membership,
               user: member, workspace: workspace,
               role: :member, status: :active)
      end

      it "creates an onboarding state with workspace_created pre-set to true" do
        expect {
          get "/api/v1/workspaces/#{workspace.slug}/onboarding",
              headers: auth_headers_for(member)
        }.to change(OnboardingState, :count).by(1)

        expect(response).to have_http_status(:ok)
        state = OnboardingState.find_by!(user: member, workspace: workspace)
        expect(state.steps["workspace_created"]).to be true
      end
    end

    context "when the user already has a completed onboarding state" do
      before do
        all_done = OnboardingState::DEFAULT_STEPS.transform_values { true }
        create(:onboarding_state, user: owner, workspace: workspace,
               steps: all_done, completed_at: 1.day.ago)
      end

      it "returns completed: true" do
        get "/api/v1/workspaces/#{workspace.slug}/onboarding",
            headers: auth_headers_for(owner)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("data", "attributes", "completed")).to be true
      end
    end

    context "when integration_connected is the only incomplete step" do
      before do
        steps = OnboardingState::DEFAULT_STEPS.merge(
          "profile_complete"       => true,
          "workspace_created"      => true,
          "first_member_invited"   => true,
          "first_campaign_created" => true,
          "integration_connected"  => false
        )
        create(:onboarding_state, user: owner, workspace: workspace, steps: steps)
      end

      it "returns completed: false" do
        get "/api/v1/workspaces/#{workspace.slug}/onboarding",
            headers: auth_headers_for(owner)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("data", "attributes", "completed")).to be false
      end
    end
  end

  describe "PATCH /api/v1/workspaces/:workspace_id/onboarding" do
    context "when completing integration_connected finishes all other steps" do
      before do
        steps = OnboardingState::DEFAULT_STEPS.merge(
          "profile_complete"       => true,
          "workspace_created"      => true,
          "first_member_invited"   => true,
          "first_campaign_created" => true,
          "integration_connected"  => false
        )
        create(:onboarding_state, user: owner, workspace: workspace, steps: steps)
      end

      it "sets completed_at and returns completed: true" do
        patch "/api/v1/workspaces/#{workspace.slug}/onboarding",
              params: { step: "integration_connected" },
              headers: auth_headers_for(owner)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("data", "attributes", "completed")).to be true

        state = OnboardingState.find_by!(user: owner, workspace: workspace)
        expect(state.completed_at).to be_present
        expect(state.steps["integration_connected"]).to be true
      end
    end

    context "when the user is an invited member with no pre-existing onboarding state" do
      let(:member) { create(:user) }

      before do
        create(:workspace_membership,
               user: member, workspace: workspace,
               role: :member, status: :active)
      end

      it "creates state with workspace_created: true before completing the step" do
        patch "/api/v1/workspaces/#{workspace.slug}/onboarding",
              params: { step: "profile_complete" },
              headers: auth_headers_for(member)

        expect(response).to have_http_status(:ok)
        state = OnboardingState.find_by!(user: member, workspace: workspace)
        expect(state.steps["workspace_created"]).to be true
        expect(state.steps["profile_complete"]).to be true
      end
    end
  end
end
