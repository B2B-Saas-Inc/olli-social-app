# frozen_string_literal: true

require "rails_helper"

# The seat, campaign and AI request limits of each plan. A workspace already over
# a limit keeps what it has and cannot add more.
RSpec.describe "Plan limits", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace) }
  let(:owner) { workspace.owner }
  let(:headers) { auth_headers_for(owner) }
  let(:base) { "/v1/workspaces/#{workspace.id}" }

  def add_member(status: :active)
    create(:workspace_membership, workspace: workspace, status: status)
  end

  def error_body
    response.parsed_body.fetch("error")
  end

  describe "seats" do
    def invite(email)
      post "#{base}/invitations", params: { email: email, role: "member" }, headers: headers, as: :json
    end

    def pending_invitation(email = "pending@example.com", **attributes)
      workspace.workspace_invitations.create!(email: email, inviter: owner, **attributes)
    end

    it "does not let a Free workspace invite a second person" do
      put_on_plan(workspace, "free")

      expect { invite("second@example.com") }.not_to change(WorkspaceInvitation, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(error_body).to include("code" => "MEMBER_LIMIT_REACHED")
    end

    it "lets a Team workspace fill its three seats" do
      put_on_plan(workspace, "team")
      add_member

      invite("third@example.com")

      expect(response).to have_http_status(:created)
    end

    it "counts pending invitations as taken seats" do
      put_on_plan(workspace, "team")
      add_member
      pending_invitation

      invite("fourth@example.com")

      expect(error_body).to include("code" => "MEMBER_LIMIT_REACHED")
    end

    it "does not count an expired invitation or an inactive member" do
      put_on_plan(workspace, "team")
      add_member
      add_member(status: :inactive)
      pending_invitation(expires_at: 1.day.ago)

      invite("third@example.com")

      expect(response).to have_http_status(:created)
    end

    it "lets a Team workspace use the extra seats Stripe bills" do
      put_on_plan(workspace, "team", stripe_subscription_id: "sub_1", user_count: 4)
      2.times { add_member }

      invite("fourth@example.com")

      expect(response).to have_http_status(:created)
    end

    it "still resends a pending invitation when every seat is taken" do
      put_on_plan(workspace, "free")
      invitation = pending_invitation

      post "#{base}/invitations/#{invitation.id}/resend", headers: headers

      expect(response).to have_http_status(:ok)
    end

    it "refuses an invitation accepted after the seats have filled" do
      put_on_plan(workspace, "team")
      invitee = create(:user)
      invitation = pending_invitation(invitee.email)
      2.times { add_member }

      post "/v1/invitations/#{invitation.token}/accept", headers: auth_headers_for(invitee)

      expect(response).to have_http_status(:unprocessable_content)
      expect(error_body).to include("code" => "MEMBER_LIMIT_REACHED")
      expect(invitee.membership_for(workspace)).to be_nil
      expect(invitation.reload.accepted_at).to be_nil
    end

    it "accepts an invitation while a seat is free" do
      put_on_plan(workspace, "team")
      invitee = create(:user)
      invitation = pending_invitation(invitee.email)
      add_member

      post "/v1/invitations/#{invitation.token}/accept", headers: auth_headers_for(invitee)

      expect(response).to have_http_status(:ok)
    end

    it "does not reactivate a member into a full workspace" do
      put_on_plan(workspace, "free")
      member = add_member(status: :inactive)

      patch "#{base}/memberships/#{member.id}", params: { membership: { status: "active" } },
                                                headers: headers, as: :json

      expect(error_body).to include("code" => "MEMBER_LIMIT_REACHED")
      expect(member.reload).to be_status_inactive
    end

    it "still changes the role of a member in a workspace over its limit" do
      put_on_plan(workspace, "free")
      member = add_member

      patch "#{base}/memberships/#{member.id}", params: { membership: { role: "admin", status: "active" } },
                                                headers: headers, as: :json

      expect(response).to have_http_status(:ok)
    end
  end

  describe "campaigns" do
    include_context "with every module on"

    def campaign(status)
      create(:campaign, workspace: workspace, creator: owner, status: status)
    end

    def create_campaign(status)
      post "#{base}/campaigns", params: { campaign: { title: "New", purpose: "awareness", status: status } },
                                headers: headers, as: :json
    end

    def update_campaign(record, attributes)
      patch "#{base}/campaigns/#{record.id}", params: { campaign: attributes }, headers: headers, as: :json
    end

    it "gives a Free workspace one active campaign" do
      put_on_plan(workspace, "free")
      create_campaign("active")
      expect(response).to have_http_status(:created)

      expect { create_campaign("active") }.not_to change(Campaign, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(error_body["details"].join).to include("1 active campaign")
    end

    it "gives a Team workspace five active campaigns" do
      put_on_plan(workspace, "team")
      4.times { campaign(:active) }

      create_campaign("active")
      expect(response).to have_http_status(:created)

      create_campaign("active")
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "does not count drafts, completed or archived campaigns" do
      put_on_plan(workspace, "free")
      campaign(:completed)
      campaign(:archived)
      campaign(:draft)

      create_campaign("active")

      expect(response).to have_http_status(:created)
    end

    it "still creates drafts at the limit" do
      put_on_plan(workspace, "free")
      campaign(:active)

      create_campaign("draft")

      expect(response).to have_http_status(:created)
    end

    it "does not activate a draft at the limit" do
      put_on_plan(workspace, "free")
      campaign(:active)
      draft = campaign(:draft)

      update_campaign(draft, status: "active")

      expect(response).to have_http_status(:unprocessable_content)
      expect(draft.reload).to be_status_draft
    end

    it "still edits and completes the active campaigns of a workspace over its limit" do
      put_on_plan(workspace, "team")
      records = Array.new(3) { campaign(:active) }
      workspace.workspace_subscription.update!(subscription_plan: plan_for("free"))

      update_campaign(records.first, title: "Renamed", status: "active")
      expect(response).to have_http_status(:ok)

      update_campaign(records.second, status: "completed")
      expect(response).to have_http_status(:ok)
    end
  end

  describe "AI requests" do
    let(:provider) { instance_double(Ai::GeminiService) }

    before do
      allow(Ai::GeminiService).to receive(:new).and_return(provider)
      allow(provider).to receive(:generate_text)
        .and_return(content: "A post", input_tokens: 10, output_tokens: 5)
    end

    def generate
      post "#{base}/ai/generate", params: { platform: "linkedin", topic: "Launch" }, headers: headers, as: :json
    end

    it "serves the hundredth request of a Free month and refuses the next" do
      put_on_plan(workspace, "free")
      log_ai_requests(workspace, 99)

      generate
      expect(response).to have_http_status(:ok)

      generate
      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body["error"]).to eq("ai_quota_exceeded")
      expect(response.parsed_body["message"]).to include("100")
      expect(provider).to have_received(:generate_text).once
    end

    it "starts each month at zero" do
      travel_to Time.utc(2026, 5, 15) do
        put_on_plan(workspace, "free")
        log_ai_requests(workspace, 100, at: Time.utc(2026, 4, 30, 23, 59))

        generate

        expect(response).to have_http_status(:ok)
      end
    end

    it "allows a Team workspace past the Free allowance" do
      put_on_plan(workspace, "team")
      log_ai_requests(workspace, 100)

      generate

      expect(response).to have_http_status(:ok)
    end

    it "refuses an avatar message at the limit and stores nothing" do
      plan_for("team").update!(limits: { "ai_generations" => 2 })
      put_on_plan(workspace, "team")
      log_ai_requests(workspace, 2)

      expect do
        post "#{base}/ai/avatar/chat", params: { message: "Hello" }, headers: headers, as: :json
      end.not_to change(AiMessage, :count)

      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body["error"]).to eq("ai_quota_exceeded")
    end

    it "tells a streaming avatar client why it refused, without reporting an error" do
      put_on_plan(workspace, "free")
      log_ai_requests(workspace, 100)
      allow(Rails.error).to receive(:report)
      events = []

      Ai::AvatarService.new(workspace: workspace, user: owner)
                       .chat_stream(conversation_id: nil, message: "Hello") { |event| events << event }

      expect(events.sole).to include('"type":"error"', "100 AI requests")
      expect(Rails.error).not_to have_received(:report)
    end

    it "reports requests used and the limit with the plan features" do
      allow(FeatureFlagService).to receive(:evaluate).and_return({})
      put_on_plan(workspace, "free")
      log_ai_requests(workspace, 3)

      get "#{base}/plan_features", headers: headers

      data = response.parsed_body.fetch("data")
      expect(data.dig("features", "max_ai_requests_per_month")).to eq(100)
      expect(data.dig("usage", "ai_requests_this_month")).to eq(3)
    end
  end
end
