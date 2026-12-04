# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::DraftPublishing", type: :request do
  include ActiveJob::TestHelper

  let(:user)      { create(:user) }
  let(:workspace) { create(:workspace) }

  let!(:membership) do
    create(:workspace_membership, user: user, workspace: workspace, role: :member, status: :active)
  end

  let!(:integration) do
    create(:integration,
           workspace: workspace, user: user, platform: "linkedin", status: :active,
           platform_settings: {
             "linkedin_user_id" => "li_123",
             "display_name" => "Test User",
             "selected_organization_id" => "org_456",
             "selected_organization_name" => "Test Org"
           })
  end

  let!(:draft) do
    create(:draft, workspace: workspace, user: user, content: "Hello LinkedIn!", platform: "linkedin")
  end

  let(:auth_headers) { auth_headers_for(user) }

  describe "POST /v1/workspaces/:workspace_id/drafts/:draft_id/publish_now" do
    let(:valid_params) { { integration_id: integration.id, author_type: "personal" } }

    it "creates an event and queues it for publishing" do
      expect do
        post "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}/publish_now",
             params: valid_params, headers: auth_headers
      end.to change(CalendarEvent, :count).by(1).and have_enqueued_job(PublishSocialPostJob)

      expect(response).to have_http_status(:created)
      event = CalendarEvent.last
      expect(event.status).to eq("publishing")
      expect(event.integration).to eq(integration)
      expect(event.author_type).to eq("personal")
      expect(event.content).to eq(draft.content)
    end

    it "refuses to post through a colleague's profile" do
      colleague = member_of(workspace, role: :admin)

      expect do
        post "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}/publish_now",
             params: valid_params, headers: auth_headers_for(colleague)
      end.not_to change(CalendarEvent, :count)
    end

    it "returns 422 when integration_id is missing" do
      post "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}/publish_now",
           params: { author_type: "personal" }, headers: auth_headers
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "returns 401 when unauthenticated" do
      post "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}/publish_now",
           params: valid_params
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /v1/workspaces/:workspace_id/drafts/:draft_id/schedule" do
    let(:future_time) { 1.hour.from_now.iso8601 }
    let(:valid_params) do
      { integration_id: integration.id, author_type: "organization", scheduled_for: future_time }
    end

    it "creates a scheduled CalendarEvent" do
      expect do
        post "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}/schedule",
             params: valid_params, headers: auth_headers
      end.to change(CalendarEvent, :count).by(1)

      expect(response).to have_http_status(:created)
      event = CalendarEvent.last
      expect(event.status).to eq("scheduled")
      expect(event.author_type).to eq("organization")
    end

    it "returns 422 when scheduled_for is in the past" do
      post "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}/schedule",
           params: valid_params.merge(scheduled_for: 1.hour.ago.iso8601),
           headers: auth_headers
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "returns 422 when scheduled_for is missing" do
      post "/v1/workspaces/#{workspace.slug}/drafts/#{draft.id}/schedule",
           params: { integration_id: integration.id, author_type: "personal" },
           headers: auth_headers
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end
end
