# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::AvatarService do
  let(:user) do
    create(
      :user,
      display_name: "Avery Admin",
      job_title: "Growth Lead",
      ai_instructions: "Prefer concise recommendations."
    )
  end
  let(:workspace) do
    create(
      :workspace,
      owner: user,
      name: "Olli Test Workspace",
      industry: "B2B SaaS",
      company_size: "11-50",
      settings: { "brand_voice" => "Helpful, specific, and optimistic." }
    )
  end
  let(:conversation) { create(:ai_conversation, user: user, workspace: workspace) }
  let(:service) { described_class.new(user: user, workspace: workspace) }

  before do
    workspace
    allow(PosthogPromptsService).to receive(:resolve).and_return("You are Olli.")
    allow(Ai::AvatarToolRegistry).to receive(:registry_for).and_return(RubyPi::Tools::Registry.new)
    allow(Ai::BaseService).to receive(:new).and_return(instance_double(Ai::BaseService, log_usage: true))
    # The context reads module flags (the Goals line); every module off here.
    allow(FeatureFlagService).to receive(:evaluate).and_return({})
  end

  describe "ruby-pi v0.1.5 agent construction" do
    it "passes history and context directly through the current Agent API" do
      agent = service.send(:build_agent, messages: [{ role: :assistant, content: "Earlier answer" }], conversation: conversation)

      expect(agent.state.messages).to eq([{ role: :assistant, content: "Earlier answer" }])
      expect(agent.state.user_data[:workspace]).to eq(workspace)
      expect(agent.state.user_data[:user]).to eq(user)
      expect(agent.state.user_data[:workspace_context]).to include("Olli Test Workspace")
      expect(agent.state.system_prompt).to eq("You are Olli.")
    end

    it "threads RubyPi configuration into primary, fallback, and compaction providers" do
      config = RubyPi::Configuration.new
      allow(service).to receive(:ruby_pi_config).and_return(config)

      model = service.send(:primary_model)
      compaction = service.send(:build_compaction)
      summary_model = compaction.instance_variable_get(:@summary_model)

      expect(model.instance_variable_get(:@config)).to equal(config)
      expect(model.primary.instance_variable_get(:@config)).to equal(config)
      expect(model.fallback.instance_variable_get(:@config)).to equal(config)

      # Compaction summary model is wrapped in Fallback so a degraded Gemini
      # does not crash mid-conversation summarization.
      expect(summary_model).to be_a(RubyPi::LLM::Fallback)
      expect(summary_model.instance_variable_get(:@config)).to equal(config)
      expect(summary_model.primary.instance_variable_get(:@config)).to equal(config)
      expect(summary_model.fallback.instance_variable_get(:@config)).to equal(config)
    end
  end

  describe "context transforms" do
    it "keeps the base system prompt separate and injects Olli context idempotently" do
      context_data = service.send(:agent_user_data)
      transform = service.send(:build_transform, context_data)
      state = RubyPi::Agent::State.new(
        system_prompt: "Base prompt",
        model: instance_double(RubyPi::LLM::BaseProvider),
        user_data: context_data
      )

      transform.call(state)
      once = state.system_prompt.dup
      transform.call(state)

      expect(state.system_prompt).to eq(once)
      expect(state.system_prompt).to include("<!-- RUBYPI_DATETIME_START -->")
      expect(state.system_prompt).to include("<!-- RUBYPI_WORKSPACE_START -->")
      expect(state.system_prompt).to include("Olli Test Workspace")
      expect(state.system_prompt).to include("<!-- RUBYPI_PREFS_START -->")
      expect(state.system_prompt).to include("Prefer concise recommendations")
      expect(service.send(:build_system_prompt)).to eq("You are Olli.")
    end
  end

  describe "streaming event subscriptions" do
    it "maps ruby-pi v0.1.5 event payloads to avatar SSE events" do
      agent = service.send(:build_agent, messages: [], conversation: conversation)
      events = []

      service.send(:register_streaming_events, agent) { |event| events << JSON.parse(event.delete_prefix("data: ")) }

      agent.emit(:text_delta, content: "Hello")
      agent.emit(:tool_execution_start, tool_name: "list_campaigns", arguments: { limit: 5 })
      agent.emit(
        :tool_execution_end,
        tool_name: "list_campaigns",
        success: true,
        result: RubyPi::Tools::Result.new(
          name: "list_campaigns",
          success: true,
          value: { campaigns: [] },
          duration_ms: 12
        ),
        duration_ms: 12
      )
      agent.emit(:provider_fallback, failed_provider: :gemini, fallback_provider: :anthropic, error: "boom")
      agent.emit(:compaction, dropped_count: 3, summary: "Earlier context")

      expect(events).to include(
        { "type" => "text_delta", "content" => "Hello" },
        { "type" => "tool_start", "tool" => "list_campaigns", "arguments" => { "limit" => 5 } },
        {
          "type" => "tool_end",
          "tool" => "list_campaigns",
          "success" => true,
          "result" => {
            "name" => "list_campaigns",
            "success" => true,
            "value" => { "campaigns" => [] },
            "error" => nil,
            "duration_ms" => 12.0
          },
          "duration_ms" => 12
        },
        { "type" => "provider_fallback", "failed_provider" => "gemini", "fallback_provider" => "anthropic" },
        { "type" => "compaction", "dropped_count" => 3 }
      )
    end
  end

  describe "chat with Gemini-style tool calls" do
    it "persists symbolized tool arguments and token usage from RubyPi::Agent::Result" do
      registry = RubyPi::Tools::Registry.new
      registry.register(
        RubyPi::Tool.define(
          name: :capture_nested_args,
          description: "Captures nested arguments",
          parameters: RubyPi::Schema.object(
            campaign: RubyPi::Schema.object(
              title: RubyPi::Schema.string("Title", required: true)
            )
          )
        ) do |args|
          expect(args).to eq(campaign: { title: "Launch" })
          { ok: true, title: args[:campaign][:title] }
        end
      )
      allow(Ai::AvatarToolRegistry).to receive(:registry_for).and_return(registry)

      first_response = RubyPi::LLM::Response.new(
        content: nil,
        tool_calls: [
          RubyPi::LLM::ToolCall.new(
            id: "gemini-call-1",
            name: "capture_nested_args",
            arguments: { "campaign" => { "title" => "Launch" } }
          )
        ],
        usage: { prompt_tokens: 11, completion_tokens: 2 },
        finish_reason: "tool_calls"
      )
      final_response = RubyPi::LLM::Response.new(
        content: "Captured Launch.",
        usage: { prompt_tokens: 7, completion_tokens: 5 },
        finish_reason: "stop"
      )
      # ruby-pi 0.1.6 Agent::Loop calls model_name and provider_name in addition
      # to complete (used in log lines and request shaping). instance_double's
      # default behavior of raising on un-stubbed methods would mask the test's
      # actual intent, so we stub all three explicitly.
      provider = instance_double(
        RubyPi::LLM::BaseProvider,
        model_name: "gemini-2.0-flash",
        provider_name: :gemini
      )
      responses = [first_response, final_response]
      allow(provider).to receive(:complete) do |**_kwargs, &block|
        block&.call(RubyPi::LLM::StreamEvent.new(type: :text_delta, data: "Captured Launch."))
        responses.shift
      end
      allow(service).to receive(:primary_model).and_return(provider)

      result = service.chat(conversation_id: conversation.id, message: "Capture a launch campaign")
      tool_message = conversation.ai_messages.find_by(role: "tool")
      assistant_message = result[:message]

      expect(tool_message.tool_name).to eq("capture_nested_args")
      expect(tool_message.tool_input).to eq("campaign" => { "title" => "Launch" })
      expect(tool_message.tool_result["success"]).to eq(true)
      expect(tool_message.tool_result["value"]).to eq("ok" => true, "title" => "Launch")
      expect(assistant_message.content).to eq("Captured Launch.")
      expect(assistant_message.input_tokens).to eq(18)
      expect(assistant_message.output_tokens).to eq(7)
    end
  end

  describe "chat_stream voice ordering" do
    it "emits the done event before audio_chunk so TTS latency does not stall the UI" do
      allow(service).to receive(:chat).never # streaming path only
      fake_agent = Object.new
      def fake_agent.run(_)
        RubyPi::Agent::Result.new(
          content: "All done.",
          messages: [],
          usage: { input_tokens: 10, output_tokens: 3 },
          stop_reason: :complete
        )
      end
      allow(service).to receive(:build_agent).and_return(fake_agent)
      allow(service).to receive(:emit_voice_chunk) do |content|
        next nil if content.blank?

        "data: #{JSON.generate(type: "audio_chunk", audio_base64: "AAAA", mime_type: "audio/mpeg")}\n\n"
      end

      events = []
      service.chat_stream(conversation_id: conversation.id, message: "hi") { |evt| events << evt }

      types = events.map { |e| JSON.parse(e.delete_prefix("data: "))["type"] }
      done_idx  = types.index("done")
      audio_idx = types.index("audio_chunk")

      expect(done_idx).not_to be_nil
      expect(audio_idx).not_to be_nil
      expect(done_idx).to be < audio_idx
    end
  end

  describe "conversation history" do
    it "collapses persisted orphan tool results into assistant context for provider compatibility" do
      create(:ai_message, ai_conversation: conversation, role: "user", content: "Show campaigns")
      create(:ai_message, :assistant, ai_conversation: conversation, content: "I'll look that up.")
      create(:ai_message, :tool, ai_conversation: conversation, tool_name: "list_campaigns", tool_result: { campaigns: [] })
      create(:ai_message, :assistant, ai_conversation: conversation, content: "No campaigns yet.")

      messages = service.send(:build_messages, conversation)

      expect(messages).to match([
                                  { role: "user", content: "Show campaigns" },
                                  { role: "assistant", content: a_string_including("[Used tool: list_campaigns] Result:", "No campaigns yet.") }
                                ])
      expect(messages).not_to include(hash_including(role: "tool"))
    end
  end

  describe "an interrupted turn" do
    it "keeps an unanswered prompt in the next call's context" do
      create(:ai_message, ai_conversation: conversation, role: "user", content: "First question")
      create(:ai_message, :assistant, ai_conversation: conversation, content: "First answer")
      create(:ai_message, ai_conversation: conversation, role: "user", content: "Interrupted question")

      messages = service.send(:build_messages, conversation)

      expect(messages).to eq([
                               { role: "user", content: "First question" },
                               { role: "assistant", content: "First answer" },
                               { role: "user", content: "Interrupted question" },
                               { role: "assistant", content: described_class::UNANSWERED_TURN_NOTE }
                             ])
    end

    it "separates two unanswered prompts instead of merging them" do
      create(:ai_message, ai_conversation: conversation, role: "user", content: "One")
      create(:ai_message, ai_conversation: conversation, role: "user", content: "Two")

      messages = service.send(:build_messages, conversation)

      expect(messages.pluck(:role)).to eq(%w[user assistant user assistant])
      expect(messages.pluck(:content)).to include("One", "Two")
    end
  end

  describe "retrying a turn by client turn id" do
    let(:fake_agent) do
      Object.new.tap do |agent|
        def agent.run(_)
          RubyPi::Agent::Result.new(content: "Answer", messages: [], usage: { input_tokens: 1, output_tokens: 1 },
                                    stop_reason: :complete)
        end
      end
    end

    it "reuses the saved prompt and its conversation when the first reply was lost" do
      first = create(:ai_conversation, user: user, workspace: workspace)
      create(:ai_message, ai_conversation: first, role: "user", content: "Plan my week", client_turn_id: "turn-abcdefgh")
      allow(service).to receive(:build_agent).and_return(fake_agent)

      result = nil
      expect do
        result = service.chat(conversation_id: nil, message: "Plan my week", client_turn_id: "turn-abcdefgh")
      end.not_to change(AiConversation, :count)

      expect(result[:conversation]).to eq(first)
      expect(first.ai_messages.where(role: "user").count).to eq(1)
      expect(first.ai_messages.chronological.pluck(:role)).to eq(%w[user assistant])
      expect(service).to have_received(:build_agent).with(hash_including(messages: []))
    end

    it "does not reuse a turn from another workspace" do
      other = create(:ai_conversation, user: user, workspace: create(:workspace))
      create(:ai_message, ai_conversation: other, role: "user", content: "Elsewhere", client_turn_id: "turn-abcdefgh")
      allow(service).to receive(:build_agent).and_return(fake_agent)

      result = service.chat(conversation_id: nil, message: "Here", client_turn_id: "turn-abcdefgh")

      expect(result[:conversation].workspace).to eq(workspace)
      expect(result[:conversation].ai_messages.where(role: "user").pluck(:content)).to eq(["Here"])
    end
  end

  describe "#classify_api_error" do
    it "identifies billing failures so operators see the actual cause" do
      # Regression: the production /avatar 503 was misreported as 'message format issue'
      # because the old classifier didn't inspect the response body. Anthropic's
      # zero-balance error has been the most common cause to date.
      err = RubyPi::ApiError.new("upstream error",
                                 response_body: '{"type":"error","error":{"message":"Your credit balance is too low to access the Anthropic API."}}')
      expect(service.send(:classify_api_error, err)).to eq(:billing)
    end

    it "identifies authentication failures" do
      err = RubyPi::ApiError.new("upstream error", response_body: '{"error":{"message":"Invalid API key"}}')
      expect(service.send(:classify_api_error, err)).to eq(:auth)
    end

    it "identifies quota / resource_exhausted (Gemini language) failures" do
      err = RubyPi::ApiError.new("upstream error", response_body: '{"error":{"status":"RESOURCE_EXHAUSTED","message":"Quota exceeded"}}')
      expect(service.send(:classify_api_error, err)).to eq(:quota)
    end

    it "falls through to :other for unrecognized errors" do
      err = RubyPi::ApiError.new("upstream error", response_body: '{"error":{"message":"Internal server error"}}')
      expect(service.send(:classify_api_error, err)).to eq(:other)
    end

    it "returns :other when the response body is empty" do
      err = RubyPi::ApiError.new("upstream error", response_body: "")
      expect(service.send(:classify_api_error, err)).to eq(:other)
    end
  end

  describe "posts prepared during a turn" do
    let(:account) { create(:social_account, workspace: workspace, user: user, name: "Ada") }

    before do
      create(:workspace_membership, user: user, workspace: workspace, role: :admin, status: :active) unless
        user.member_of?(workspace)
    end

    it "puts the exact text under the reply and lets the next message confirm it" do
      turn = conversation.ai_messages.create!(role: "user", content: "Post our news")
      service.instance_variable_set(:@turn, turn)
      Ai::SocialPublishing.new(workspace: workspace, user: user, conversation: conversation, turn: turn)
                          .direct_post({ content: "We shipped today", social_account_id: account.id })

      reply = service.send(:save_assistant_response, conversation, "Here it is.")

      expect(reply.content).to start_with("Here it is.")
      expect(reply.content).to include("Not published yet", "Ada (LinkedIn personal profile)", "We shipped today")

      answer = conversation.ai_messages.create!(role: "user", content: "publish", created_at: reply.created_at + 1)
      result = Ai::SocialPublishing.new(workspace: workspace, user: user, conversation: conversation, turn: answer)
                                   .confirm_publish
      expect(result).to include(success: true)
    end

    it "leaves other replies alone" do
      service.instance_variable_set(:@turn, conversation.ai_messages.create!(role: "user", content: "Hi"))

      expect(service.send(:save_assistant_response, conversation, "Hello").content).to eq("Hello")
    end
  end
end
