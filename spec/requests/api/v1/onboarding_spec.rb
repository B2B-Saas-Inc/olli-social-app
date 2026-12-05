# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::Onboarding", type: :request do
  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }

  describe "GET /v1/workspaces/:workspace_id/onboarding" do
    context "when the user is an invited member with no pre-existing onboarding state" do
      let(:member) { create(:user) }

      before do
        create(:workspace_membership,
               user: member, workspace: workspace,
               role: :member, status: :active)
      end

      it "creates an onboarding state with workspace_created pre-set to true" do
        expect do
          get "/v1/workspaces/#{workspace.slug}/onboarding",
              headers: auth_headers_for(member)
        end.to change(OnboardingState, :count).by(1)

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
        get "/v1/workspaces/#{workspace.slug}/onboarding",
            headers: auth_headers_for(owner)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("data", "attributes", "completed")).to be true
      end
    end

    context "when integration_connected is the only incomplete step" do
      before do
        steps = OnboardingState::DEFAULT_STEPS.merge(
          "profile_complete" => true,
          "workspace_created" => true,
          "first_member_invited" => true,
          "first_campaign_created" => true,
          "integration_connected" => false
        )
        create(:onboarding_state, user: owner, workspace: workspace, steps: steps)
      end

      it "returns completed: false" do
        get "/v1/workspaces/#{workspace.slug}/onboarding",
            headers: auth_headers_for(owner)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("data", "attributes", "completed")).to be false
      end
    end
  end

  describe "GET /v1/workspaces/:workspace_id/onboarding with integrations" do
    def fetch_onboarding
      get "/v1/workspaces/#{workspace.slug}/onboarding",
          headers: auth_headers_for(owner)
    end

    def saved_state
      OnboardingState.find_by!(user: owner, workspace: workspace)
    end

    context "with an active integration" do
      before { create(:integration, workspace: workspace, user: owner) }

      it "ticks integration_connected" do
        fetch_onboarding

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.dig("data", "attributes", "steps", "integration_connected")).to be true
        expect(saved_state.steps["integration_connected"]).to be true
      end

      it "adds no step beyond the defaults" do
        fetch_onboarding

        expect(response.parsed_body.dig("data", "attributes", "steps").keys)
          .to match_array(OnboardingState::DEFAULT_STEPS.keys)
        expect(saved_state.steps.keys).to match_array(OnboardingState::DEFAULT_STEPS.keys)
      end

      it "sets completed_at when it was the only incomplete step" do
        steps = OnboardingState::DEFAULT_STEPS.transform_values { true }.merge("integration_connected" => false)
        create(:onboarding_state, user: owner, workspace: workspace, steps: steps)

        fetch_onboarding

        expect(response.parsed_body.dig("data", "attributes", "completed")).to be true
        expect(response.parsed_body.dig("data", "attributes", "completed_at")).to be_present
        expect(saved_state.completed_at).to be_present
      end
    end

    context "with only an inactive integration" do
      before { create(:integration, workspace: workspace, user: owner, status: :inactive) }

      it "leaves integration_connected unticked and adds no step" do
        fetch_onboarding

        expect(saved_state.steps).to eq(OnboardingState::DEFAULT_STEPS)
      end
    end
  end

  describe "PATCH /v1/workspaces/:workspace_id/onboarding" do
    context "when completing integration_connected finishes all other steps" do
      before do
        steps = OnboardingState::DEFAULT_STEPS.merge(
          "profile_complete" => true,
          "workspace_created" => true,
          "first_member_invited" => true,
          "first_campaign_created" => true,
          "integration_connected" => false
        )
        create(:onboarding_state, user: owner, workspace: workspace, steps: steps)
      end

      it "sets completed_at and returns completed: true" do
        patch "/v1/workspaces/#{workspace.slug}/onboarding",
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
        patch "/v1/workspaces/#{workspace.slug}/onboarding",
              params: { step: "profile_complete" },
              headers: auth_headers_for(member)

        expect(response).to have_http_status(:ok)
        state = OnboardingState.find_by!(user: member, workspace: workspace)
        expect(state.steps["workspace_created"]).to be true
        expect(state.steps["profile_complete"]).to be true
      end
    end

    context "with the owner's onboarding underway" do
      let!(:state) do
        create(:onboarding_state, user: owner, workspace: workspace,
                                  steps: OnboardingState::DEFAULT_STEPS.merge("workspace_created" => true))
      end

      def update_onboarding(body)
        patch "/v1/workspaces/#{workspace.slug}/onboarding",
              params: body, headers: auth_headers_for(owner), as: :json
      end

      def expect_refusal(message)
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["error"]).to include("code" => "VALIDATION_ERROR", "message" => match(message))
        expect { state.reload }.not_to(change(state, :attributes))
      end

      it "completes every step in a list" do
        update_onboarding(steps: %w[profile_complete first_member_invited])

        expect(response).to have_http_status(:ok)
        expect(state.reload.steps).to include("profile_complete" => true, "first_member_invited" => true)
      end

      it "changes nothing when no step is named" do
        update_onboarding(steps: [])

        expect(response).to have_http_status(:ok)
        expect { state.reload }.not_to(change(state, :attributes))
      end

      it "refuses an unknown step" do
        update_onboarding(step: "connect_integration")

        expect_refusal(/Unknown onboarding step.*integration_connected/)
      end

      it "refuses a whole list that holds an unknown step" do
        update_onboarding(steps: %w[profile_complete made_up_step])

        expect_refusal(/Unknown onboarding step/)
      end

      {
        "an array" => %w[profile_complete],
        "an object" => { "profile_complete" => true },
        "a number" => 5,
        "true" => true
      }.each do |description, value|
        it "refuses a step that is #{description}" do
          update_onboarding(step: value)

          expect_refusal(/Unknown onboarding step/)
        end
      end

      {
        "a string" => "profile_complete",
        "an object" => { "profile_complete" => true },
        "a number" => 5,
        "true" => true
      }.each do |description, value|
        it "refuses steps given as #{description}" do
          update_onboarding(steps: value)

          expect_refusal(/steps must be a list/)
        end
      end

      it "refuses a list holding something other than a step key" do
        update_onboarding(steps: ["profile_complete", { "first_member_invited" => true }])

        expect_refusal(/Unknown onboarding step/)
      end
    end

    context "when a refused request comes from a user with no onboarding state" do
      it "creates none" do
        expect do
          patch "/v1/workspaces/#{workspace.slug}/onboarding",
                params: { step: "made_up_step" },
                headers: auth_headers_for(owner)
        end.not_to change(OnboardingState, :count)

        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end
end
