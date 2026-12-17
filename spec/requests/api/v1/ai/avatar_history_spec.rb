# frozen_string_literal: true

require "rails_helper"

# The Ask Olli panel's History: what it lists, what can be opened or deleted,
# and who may use it.
RSpec.describe "Avatar conversation history", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:workspace) { create(:workspace) }
  let(:user) { workspace.owner }
  let(:headers) { auth_headers_for(user) }
  let(:base) { "/v1/workspaces/#{workspace.id}/ai/avatar" }

  before { put_on_plan(workspace, "team") }

  def conversation_in(target_workspace, owner: user, **attributes)
    create(:ai_conversation, workspace: target_workspace, user: owner, **attributes).tap do |conversation|
      create(:ai_message, ai_conversation: conversation, content: "What should I post?")
      create(:ai_message, :assistant, ai_conversation: conversation, content: "Try a launch recap.")
    end
  end

  describe "listing" do
    it "returns the user's conversations in this workspace as an array" do
      conversation = conversation_in(workspace, title: "Launch ideas")

      get "#{base}/conversations", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["data"]).to contain_exactly(
        a_hash_including("id" => conversation.id, "title" => "Launch ideas")
      )
    end

    it "leaves out other users, other workspaces and deleted threads" do
      other_workspace = create(:workspace)
      create(:workspace_membership, workspace: other_workspace, user: user)
      conversation_in(other_workspace)
      conversation_in(workspace, owner: create(:workspace_membership, workspace: workspace).user)
      conversation_in(workspace, status: "deleted")

      get "#{base}/conversations", headers: headers

      expect(response.parsed_body["data"]).to eq([])
    end
  end

  describe "opening and deleting" do
    it "opens a conversation with its messages and a tool outcome, not the raw tool result" do
      conversation = conversation_in(workspace)
      create(:ai_message, :tool, ai_conversation: conversation, tool_result: { "success" => false, "error" => "secret" })
      create(:ai_message, :tool, ai_conversation: conversation, tool_name: "legacy", tool_result: { "campaigns" => [] })

      get "#{base}/conversations/#{conversation.id}", headers: headers

      messages = response.parsed_body.dig("data", "messages")
      expect(messages.pluck("role")).to eq(%w[user assistant tool tool])
      expect(messages.last(2).pluck("outcome")).to eq(%w[failed unknown])
      expect(messages.to_s).not_to include("secret")
    end

    it "sends the run a write_posts_with_agents call started, for its progress card" do
      conversation = conversation_in(workspace)
      create(:ai_message, :tool, ai_conversation: conversation, tool_name: "write_posts_with_agents",
                                 tool_result: { "success" => true,
                                                "value" => { "agent_run_id" => "run-1", "message" => "secret" } })

      get "#{base}/conversations/#{conversation.id}", headers: headers

      tool = response.parsed_body.dig("data", "messages").last
      expect(tool).to include("agent_run_id" => "run-1", "outcome" => "succeeded")
      expect(tool.to_s).not_to include("secret")
    end

    it "refuses the user's own conversation from another workspace and keeps it intact" do
      other_workspace = create(:workspace)
      create(:workspace_membership, workspace: other_workspace, user: user)
      elsewhere = conversation_in(other_workspace)

      get "#{base}/conversations/#{elsewhere.id}", headers: headers
      expect(response).to have_http_status(:not_found)

      expect { delete "#{base}/conversations/#{elsewhere.id}", headers: headers }
        .not_to change(AiMessage, :count)
      expect(response).to have_http_status(:not_found)
      expect(elsewhere.reload.ai_messages.pluck(:content))
        .to eq(["What should I post?", "Try a launch recap."])
    end

    it "deletes a conversation in this workspace" do
      conversation = conversation_in(workspace)

      delete "#{base}/conversations/#{conversation.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(AiConversation.exists?(conversation.id)).to be(false)
    end
  end

  describe "retention" do
    it "hides, refuses and will not continue a thread older than the Free plan keeps" do
      expired = travel_to(8.days.ago) { conversation_in(workspace) }
      recent = conversation_in(workspace)
      workspace.workspace_subscription.update!(subscription_plan: plan_for("free"))

      service = Ai::ConversationService.new(workspace: workspace, user: user)
      expect(service.visible_conversations).to contain_exactly(recent)
      expect { Ai::AvatarService.new(workspace: workspace, user: user).send(:find_or_create_conversation, expired.id) }
        .to raise_error(ActiveRecord::RecordNotFound)
    end

    it "marks expired threads deleted in the daily job" do
      expired = travel_to(8.days.ago) { conversation_in(workspace) }
      workspace.workspace_subscription.update!(subscription_plan: plan_for("free"))

      Recurring::ExpireAiConversationsJob.perform_now

      expect(expired.reload.status).to eq("deleted")
    end

    it "keeps Team threads indefinitely" do
      old = travel_to(1.year.ago) { conversation_in(workspace) }

      get "#{base}/conversations/#{old.id}", headers: headers

      expect(response).to have_http_status(:ok)
    end
  end

  describe "plan access" do
    it "refuses a Free workspace before saving a turn or calling the model" do
      workspace.workspace_subscription.update!(subscription_plan: plan_for("free"))
      allow(Ai::AvatarService).to receive(:new)

      expect do
        post "#{base}/chat", params: { message: "Hello" }, headers: headers, as: :json
      end.not_to change(AiMessage, :count)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body["code"]).to eq("feature_not_available")
      expect(Ai::AvatarService).not_to have_received(:new)
    end

    it "refuses voice on a Free workspace" do
      workspace.workspace_subscription.update!(subscription_plan: plan_for("free"))
      allow(Ai::VoiceService).to receive(:new)

      post "/v1/workspaces/#{workspace.id}/ai/voice/synthesize", params: { text: "Hi" }, headers: headers, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(Ai::VoiceService).not_to have_received(:new)
    end
  end

  describe "retrying a turn" do
    def chat(params)
      post "#{base}/chat", params: { message: "Plan my week" }.merge(params), headers: headers, as: :json
    end

    it "rejects a malformed client turn id" do
      chat(client_turn_id: "bad id!")

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "returns the recorded reply without saving the prompt again or calling the model" do
      conversation = create(:ai_conversation, workspace: workspace, user: user)
      create(:ai_message, ai_conversation: conversation, content: "Plan my week", client_turn_id: "turn-12345678")
      reply = create(:ai_message, :assistant, ai_conversation: conversation, content: "Here's a plan.")
      allow(RubyPi::Agent).to receive(:new)

      expect { chat(client_turn_id: "turn-12345678") }.not_to change(AiMessage, :count)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "message", "id")).to eq(reply.id)
      expect(response.parsed_body.dig("data", "conversation", "id")).to eq(conversation.id)
      expect(RubyPi::Agent).not_to have_received(:new)
    end
  end
end
