# frozen_string_literal: true

require "ruby_pi"
require "base64"

module Ai
  # AvatarService — AI avatar agent powered by the ruby-pi harness.
  #
  # Wraps ::RubyPi::Agent to provide both streaming (SSE) and non-streaming chat
  # interfaces for the Olli avatar. The agent executes a think-act-observe loop,
  # calling workspace tools (campaigns, drafts, analytics, etc.) as needed to
  # fulfill user requests.
  #
  # Tools are loaded from Ai::AvatarToolRegistry, which defines all 35 tools
  # using the ruby-pi Tool.define DSL with proper ::RubyPi::Tools::Definition objects.
  #
  # Models: Gemini primary with Anthropic fallback (configurable via ENV).
  #
  # Phase 3 additions:
  # - WorkspaceContextEnricher injects workspace/user/campaign context into the system prompt
  # - AvatarContextService coordinates all context dimensions into agent state.user_data
  # - ::RubyPi::Context::Compaction auto-summarizes long conversations (12K token window)
  # - ::RubyPi::Context::Transform composes datetime, workspace, and user preference injections
  #
  # Phase 5 additions:
  # - Voice SSE is emitted directly by Olli after agent completion when enabled
  #
  # Usage (streaming — preferred for frontend SSE):
  #   service = Ai::AvatarService.new(user: current_user, workspace: current_workspace)
  #   service.chat_stream(conversation_id: conv.id, message: "Create a LinkedIn post") do |event|
  #     response.stream.write(event) # yields SSE-formatted strings
  #   end
  #
  # Usage (non-streaming — synchronous fallback, preserves existing behavior):
  #   result = Ai::AvatarService.new(user: current_user, workspace: current_workspace)
  #                              .chat(conversation_id: conv.id, message: "Show campaigns")
  class AvatarService
    # Default system prompt used when the PostHog remote prompt is unavailable
    # and no local prompt file exists on disk.
    DEFAULT_SYSTEM_PROMPT = <<~PROMPT
      You are Olli, an AI assistant for social media management. You help teams create content,
      manage campaigns, analyze performance, and coordinate LinkedIn activity.

      You have access to tools to interact with the workspace data. Always use tools to fetch
      real data rather than making assumptions. Be concise, actionable, and professional.

      When the user asks about workspace data (campaigns, ICPs, content, analytics), always
      use the appropriate tool to fetch current data before responding.

      When the user asks you to create or modify resources (campaigns, ICPs, drafts, calendar events),
      use the appropriate creation/update tool and confirm the result.

      Publishing takes two turns. First prepare the post and end your reply: the user is shown the
      exact text under it. Call confirm_publish only after their next message confirms it. New text
      for a post that is already scheduled to publish, and a LinkedIn message reply, are confirmed
      the same way.

      Provide specific, data-driven insights when discussing analytics or performance.
    PROMPT

    # Added to the system prompt where Olli's agents are on (phase 4): the
    # avatar interviews, then hands posts for the writers' networks to the
    # orchestrator.
    AGENT_GUIDANCE = <<~PROMPT.freeze
      Writing posts: this workspace has Olli's writer agents. When the user wants a post for
      #{::Platforms.names(connector: "or")}, don't write it yourself: hand it to them with
      write_posts_with_agents.
      - First make sure you know what the post is about and which networks. If the user gave only a topic, ask
        one question for a concrete detail: something that happened, a number, an example, or their own view.
        Ask one question at a time, and put every detail they give into the goal.
      - If write_posts_with_agents answers needs_detail, ask the user for that detail in your own words. If they
        have nothing to add, call it again with no_more_detail: true.
      - Once it starts, say the agents are drafting: their progress shows in this chat, and the drafts land in
        Drafts, where the user reviews and schedules them. Never write, paste or guess the post text yourself.
      - If a writer asks for a detail, the user may answer here: call write_posts_with_agents again for that
        network with the answer in the goal.
      - get_agent_run says how a run went, with the drafts' text.
      - When the user states a lasting fact about the company (what it sells, who it serves, something it never
        says), offer to note it for the agents; with their yes, call propose_context_note. An admin approves it.
      - For other networks, generate_content still writes the post.
    PROMPT

    # Maximum tool-call iterations the agent will perform per request before
    # returning a final answer. Prevents runaway loops.
    MAX_TOOL_ITERATIONS = 10

    # Maximum number of conversation messages included in the context window.
    # Older messages are trimmed to stay within token budgets.
    MAX_CONTEXT_MESSAGES = 50

    # Stands in for a reply that was never recorded, so an interrupted turn's
    # prompt stays in context without two user messages in a row.
    UNANSWERED_TURN_NOTE = "(No reply was recorded for the previous message.)"

    # @param workspace [Workspace] the active workspace scope
    # @param user [User] the authenticated user driving the conversation
    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # Streaming chat: yields SSE-formatted event strings to the caller block.
    #
    # Events emitted:
    #   - text_delta  — incremental content token from the model
    #   - tool_start  — a tool invocation has begun
    #   - tool_end    — a tool invocation has completed (success/failure)
    #   - audio_chunk — base64-encoded MP3 audio from ElevenLabs voice synthesis (when enabled)
    #   - provider_fallback — primary LLM failed and fallback provider restarted generation
    #   - compaction — long conversation context was summarized
    #   - done        — final assembled response content
    #   - error       — an error occurred during generation
    #
    # @param conversation_id [String, nil] existing conversation UUID, or nil for new
    # @param message [String] the user's input message
    # @yield [String] SSE-formatted event string ("data: {...}\n\n")
    def chat_stream(conversation_id:, message:, &)
      return unless block_given?

      check_quota!
      conversation = find_or_create_conversation(conversation_id)

      # Build prior conversation context before persisting the current message.
      # RubyPi::Agent#run appends the current prompt to state, so including the
      # just-created user row here would duplicate the current turn.
      messages = build_messages(conversation)

      # Persist the incoming user message
      @turn = conversation.ai_messages.create!(role: "user", content: message)

      # Auto-generate a title from the first user message in the conversation
      generate_title_if_needed(conversation)

      start_trace(conversation)

      # Construct the ruby-pi agent with streaming event subscriptions
      agent = build_agent(messages: messages, conversation: conversation, &)

      # Execute the agent loop — events fire via subscriptions above
      result = run_traced(agent, message)

      # Persist the final assistant response
      assistant_message = save_assistant_response(conversation, result)

      # Yield the final "done" event before voice synthesis so the UI can
      # finalize the message immediately. ElevenLabs TTS commonly takes 1–3s
      # and would otherwise stall the SSE response between text completion
      # and the done event. The frontend handles audio_chunk events that
      # arrive after done without ordering dependencies.
      yield sse_event("done", {
                        content: assistant_message.content,
                        conversation_id: conversation.id
                      })

      if (audio_event = emit_voice_chunk(assistant_message.content))
        yield audio_event
      end
    rescue UsageEnforcementService::QuotaExceededError => e
      # A used-up allowance is not a fault to report.
      yield sse_event("error", { message: e.message })
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Streaming error: #{e.class}: #{e.message}\n#{e.backtrace&.first(5)&.join("\n")}")
      Rails.error.report(e, handled: true, context: { user_id: @user.id, feature: "avatar_chat" })
      yield sse_event("error", { message: user_facing_error_message(e) }) if block_given?
    end

    # Non-streaming chat (synchronous fallback).
    #
    # Preserves the exact interface of the original pre-Pi implementation:
    # accepts a conversation_id and message, returns a hash with :message
    # and :conversation keys.
    #
    # @param conversation_id [String, nil] existing conversation UUID, or nil for new
    # @param message [String] the user's input message
    # @param client_turn_id [String, nil] the client's id for this turn. A retry
    #   that repeats it reuses the prompt saved the first time, in the same
    #   conversation, and returns the recorded reply without calling the model.
    # @return [Hash] { message: AiMessage, conversation: AiConversation }
    def chat(conversation_id:, message:, client_turn_id: nil)
      previous = find_turn(client_turn_id)
      if previous && (reply = recorded_reply(previous))
        return { message: reply, conversation: previous.ai_conversation,
                 agent_run_ids: agent_run_ids(previous, reply) }
      end

      check_quota!
      conversation = previous&.ai_conversation || find_or_create_conversation(conversation_id)

      # Build prior conversation context before persisting the current message.
      # RubyPi::Agent#run appends the current prompt to state, so the current
      # turn's row must not be part of it.
      messages = build_messages(conversation, excluding: previous)

      if previous
        @turn = previous
        message = previous.content
      else
        @turn = conversation.ai_messages.create!(role: "user", content: message, client_turn_id: client_turn_id)
      end

      # Auto-generate a title from the first user message
      generate_title_if_needed(conversation)

      start_trace(conversation)

      # Build the agent (no streaming subscriptions)
      agent = build_agent(messages: messages, conversation: conversation)

      # Execute the agent loop synchronously
      result = run_traced(agent, message)

      # Persist and return the assistant response
      assistant_message = save_assistant_response(conversation, result)

      {
        message: assistant_message,
        conversation: conversation,
        agent_run_ids: agent_run_ids(@turn, assistant_message)
      }
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Chat error: #{e.class}: #{e.message}\n#{e.backtrace&.first(5)&.join("\n")}")
      raise
    end

    private

    def visible_conversations
      Ai::ConversationService.new(workspace: @workspace, user: @user).visible_conversations
    end

    # The user row an earlier attempt at this turn saved, if any.
    def find_turn(client_turn_id)
      return if client_turn_id.blank?

      AiMessage.find_by(ai_conversation: visible_conversations, role: "user", client_turn_id: client_turn_id)
    end

    # The assistant reply recorded for a user turn: the next non-tool message,
    # when it is an assistant one.
    def recorded_reply(turn)
      following = turn.ai_conversation.ai_messages
                      .where(role: %w[user assistant])
                      .where("created_at > ?", turn.created_at)
                      .order(:created_at)
                      .first
      following if following&.assistant_message?
    end

    def check_quota!
      UsageEnforcementService.new(@workspace).check_ai_request_quota!
    end

    # One trace per user turn, grouped into a session per conversation. Held on
    # the instance because tools can run on their own threads.
    def start_trace(conversation)
      @trace = Ai::Observability.start_trace(user: @user, workspace: @workspace, feature: "avatar_chat",
                                             session_id: conversation.id)
      @tool_started_at = Concurrent::Map.new
    end

    def run_traced(agent, message)
      started = monotonic
      result = agent.run(message)
      error = result.error if result.respond_to?(:error)
      Ai::Observability.trace_event(trace: @trace, latency: monotonic - started, input: message,
                                    output: (result.content if result.respond_to?(:content)), error: error)
      Rails.error.report(error, handled: true, context: { user_id: @user.id, feature: "avatar_chat" }) if error
      result
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    # Finds an existing conversation by ID or creates a new one scoped to the
    # current workspace and user.
    #
    # @param conversation_id [String, nil] UUID of an existing conversation
    # @return [AiConversation]
    def find_or_create_conversation(conversation_id)
      if conversation_id.present?
        visible_conversations.find(conversation_id)
      else
        @workspace.ai_conversations.create!(
          user: @user,
          title: "New conversation",
          status: "active",
          metadata: {}
        )
      end
    end

    # Assembles prior conversation messages for the agent. The system prompt is
    # passed separately via RubyPi::Agent.new(system_prompt: ...), and the
    # current user prompt is appended by RubyPi::Agent#run, so this method must
    # include only previously persisted conversation messages.
    #
    # Tool messages from the database lack the tool_call_id and preceding
    # assistant tool_use metadata required by Anthropic's Messages API.
    # Sending them as role: "tool" would cause ruby-pi to emit orphaned
    # tool_result blocks with tool_use_id: "unknown", triggering HTTP 400
    # errors when Gemini falls back to Anthropic.
    #
    # To avoid this, persisted tool interactions are collapsed into plain-text
    # assistant summaries that both Gemini and Anthropic accept without
    # requiring structured tool_use / tool_result pairing.
    #
    # A user message that never got a reply (the earlier turn was interrupted)
    # stays in the context, followed by a short note, so the model still sees
    # what was asked and the roles keep alternating.
    #
    # @param conversation [AiConversation]
    # @param excluding [AiMessage, nil] the current turn's own row, when a retry
    #   reuses one; RubyPi::Agent#run adds the prompt itself
    # @return [Array<Hash>] messages in ruby-pi internal format
    def build_messages(conversation, excluding: nil)
      rows = conversation.ai_messages.chronological
      rows = rows.where.not(id: excluding.id) if excluding
      history = rows.last(MAX_CONTEXT_MESSAGES)

      # NOTE: The system prompt is NOT included here. It is passed separately
      # via Agent.new(system_prompt:) and prepended by the agent's Loop before
      # each LLM call (Loop#build_llm_messages). Including it here would
      # cause it to appear twice in the messages array.
      messages = []

      history.each do |msg|
        case msg.role
        when "user"
          messages << { role: "assistant", content: UNANSWERED_TURN_NOTE } if messages.last&.dig(:role) == "user"
          messages << { role: "user", content: msg.content }
        when "assistant"
          # Merge into the preceding assistant message if it exists, to avoid
          # consecutive same-role messages (which Anthropic rejects with 400).
          if messages.last && messages.last[:role] == "assistant"
            messages.last[:content] = "#{messages.last[:content]}\n\n#{msg.content}"
          else
            messages << { role: "assistant", content: msg.content }
          end
        when "tool"
          # Collapse tool results into the preceding assistant message.
          # The DB does not persist tool_call_id or the preceding assistant
          # message's tool_calls metadata, so we cannot reconstruct the
          # structured tool_use / tool_result pairs that Anthropic requires.
          # Appending to the preceding assistant message preserves the
          # conversational context while maintaining the strict alternating
          # user/assistant role sequence that LLM APIs require.
          tool_summary = "[Used tool: #{msg.tool_name}] Result: #{msg.tool_result.to_json.truncate(500)}"
          if messages.last && messages.last[:role] == "assistant"
            messages.last[:content] = "#{messages.last[:content]}\n\n#{tool_summary}"
          else
            # Orphaned tool result (no preceding assistant message) — wrap it
            # in an assistant message to keep the role sequence valid.
            messages << { role: "assistant", content: tool_summary }
          end
        end
      end

      messages << { role: "assistant", content: UNANSWERED_TURN_NOTE } if messages.last&.dig(:role) == "user"

      # Final safety pass: merge any remaining consecutive same-role messages.
      # This handles edge cases like DB rows that were manually edited or
      # conversations imported from other systems.
      merged = []
      messages.each do |msg|
        if merged.last && merged.last[:role] == msg[:role]
          merged.last[:content] = "#{merged.last[:content]}\n\n#{msg[:content]}"
        else
          merged << msg
        end
      end

      merged
    end

    # Constructs the ::RubyPi::Agent instance with model configuration, tools,
    # iteration limits, context transforms, compaction, and lifecycle callbacks.
    #
    # When a block is given, streaming event subscriptions are registered so
    # that text deltas, tool start/end, fallback, compaction, and error events
    # are yielded as SSE events. Voice is emitted by Olli after the final
    # assistant response is persisted, outside ruby-pi's closed event set.
    #
    # @param messages [Array<Hash>] pre-built conversation messages
    # @param conversation [AiConversation] the active conversation record
    # @yield [String] optional SSE event string (only in streaming mode)
    # @return [::RubyPi::Agent]
    def build_agent(messages:, conversation:, &)
      context_data = agent_user_data

      agent = ::RubyPi::Agent.new(
        system_prompt: build_system_prompt,
        model: primary_model,
        tools: build_tool_registry(conversation),
        max_iterations: MAX_TOOL_ITERATIONS,
        transform_context: build_transform(context_data),
        messages: messages,
        compaction: build_compaction,
        before_tool_call: method(:log_tool_call_start),
        after_tool_call: ->(tc, result) { handle_tool_call_end(tc, result, conversation) },
        user_data: context_data
      )

      # Register streaming event subscriptions when a block is provided
      register_streaming_events(agent, &) if block_given?

      agent
    end

    # Configures the primary LLM model with automatic fallback.
    #
    # Primary: Google Gemini (fast, cost-effective for most avatar interactions)
    # Fallback: Anthropic Claude (higher-quality reasoning when Gemini is unavailable)
    #
    # Both model identifiers are configurable via environment variables.
    #
    # @return [::RubyPi::LLM::Fallback]
    def primary_model
      config = ruby_pi_config

      ::RubyPi::LLM::Fallback.new(
        primary: avatar_model(
          :gemini,
          ENV.fetch("AVATAR_GEMINI_MODEL", ModelCatalog.default_model(:gemini)),
          config: config
        ),
        fallback: avatar_model(
          :anthropic,
          ENV.fetch("AVATAR_ANTHROPIC_MODEL", ModelCatalog.default_model(:anthropic)),
          config: config
        ),
        config: config
      )
    end

    # Builds a RubyPi provider with the avatar-specific configuration threaded
    # directly into the provider. Ruby-pi v0.1.5 resolves provider settings at
    # model construction time, so passing config here is the important bit.
    def avatar_model(provider, name, config: ruby_pi_config, span_name: "avatar_chat")
      model = ::RubyPi::LLM.model(provider, name, config: config)
      Ai::ObservedRubyPiProvider.wrap(model, trace: @trace, span_name: span_name)
    end

    # Returns the configuration used by all avatar RubyPi providers.
    def ruby_pi_config
      RubyPi.configuration
    end

    # User data consumed by transform_context. Keeping this explicit avoids
    # duplicating workspace context in both the base system prompt and the
    # ruby-pi transform pipeline.
    def agent_user_data
      Ai::AvatarContextService.new(user: @user, workspace: @workspace).build.merge(
        workspace: @workspace,
        user: @user
      )
    end

    # Registers SSE streaming event subscriptions on the agent.
    #
    # Each event type maps to an SSE event that the controller streams to the
    # client via ActionController::Live.
    #
    # @param agent [::RubyPi::Agent]
    # @yield [String] SSE event string
    def register_streaming_events(agent, &block)
      # Fired for each token/chunk of the model's text response
      agent.on(:text_delta) do |data|
        block.call(sse_event("text_delta", { content: data[:content] }))
      end

      # Fired when the agent begins executing a tool
      agent.on(:tool_execution_start) do |data|
        block.call(sse_event("tool_start", {
                               tool: data[:tool_name],
                               arguments: data[:arguments] || {}
                             }))
      end

      # Fired when a tool execution completes
      agent.on(:tool_execution_end) do |data|
        block.call(sse_event("tool_end", {
          tool: data[:tool_name],
          success: data[:success],
          result: normalize_tool_result(data[:result]),
          duration_ms: data[:duration_ms]
        }.compact))
      end

      # Fired when RubyPi::LLM::Fallback switches providers mid-stream.
      # The frontend should discard any text_delta content received before
      # this event because ruby-pi restarts generation with the fallback model.
      agent.on(:provider_fallback) do |data|
        block.call(sse_event("provider_fallback", {
                               failed_provider: data[:failed_provider],
                               fallback_provider: data[:fallback_provider]
                             }))
      end

      # Fired when ruby-pi compacts a long conversation into a summary message.
      agent.on(:compaction) do |data|
        block.call(sse_event("compaction", {
                               dropped_count: data[:dropped_count]
                             }))
      end

      # Fired when an unrecoverable error occurs during generation
      agent.on(:error) do |data|
        block.call(sse_event("error", { message: user_facing_error_message(data[:error]) }))
      end
    end

    # Builds the base system prompt. Olli business context is injected by the
    # ruby-pi transform pipeline so Gemini receives it via systemInstruction
    # without duplicating context in the persisted message history.
    #
    # @return [String]
    def build_system_prompt
      [resolved_system_prompt, (AGENT_GUIDANCE if agents_on?)].compact.join("\n\n")
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Failed to build system prompt: #{e.message}")
      DEFAULT_SYSTEM_PROMPT
    end

    def agents_on?
      ::Agents::Control.reason(::Agents::Orchestrator.agent_name, @workspace).nil?
    end

    # The writer agents runs the avatar started between +turn+ and +reply+, so
    # the chat can show their progress with the reply.
    def agent_run_ids(turn, reply)
      turn.ai_conversation.ai_messages
          .where(role: "tool", tool_name: Ai::AvatarAgentTools::DELEGATE, created_at: turn.created_at..reply.created_at)
          .order(:created_at)
          .filter_map { |message| Ai::AvatarAgentTools.started_run_id(message.tool_result) }
    end

    # Resolves the system prompt using the PostHog remote prompt service,
    # falling back to a local file, then to the hardcoded default.
    #
    # @return [String] the resolved system prompt text
    def resolved_system_prompt
      @resolved_system_prompt ||= PosthogPromptsService.resolve(
        "avatar_prompt",
        default: local_system_prompt
      )
    end

    # Attempts to load a system prompt from a local file on disk. Falls back
    # to DEFAULT_SYSTEM_PROMPT if the file does not exist.
    #
    # @return [String]
    def local_system_prompt
      File.read(Rails.root.join("app/prompts/avatar_system_prompt.txt"))
    rescue Errno::ENOENT
      DEFAULT_SYSTEM_PROMPT
    end

    # Builds the context transform pipeline for the RubyPi agent.
    # Composes three transforms that run in sequence before each LLM call:
    #
    # 1. inject_datetime — Adds current date/time awareness
    # 2. inject_workspace_context — Adds workspace/user/campaign context
    # 3. inject_user_preferences — Adds user-specific AI instructions
    #
    # Context data is pre-computed once via AvatarContextService and captured
    # in the closure, so it is not re-fetched on every LLM call.
    #
    # @return [::RubyPi::Context::Transform]
    def build_transform(context_data = nil)
      # Pre-build context once so it is not re-fetched on every LLM call
      context_data ||= Ai::AvatarContextService.new(user: @user, workspace: @workspace).build

      ::RubyPi::Context::Transform.compose(
        # Injects the current date/time so the model knows "today"
        ::RubyPi::Context::Transform.inject_datetime,

        # Injects Olli-specific business context. Ruby-pi owns provider-specific
        # systemInstruction formatting and idempotent prompt markers.
        ::RubyPi::Context::Transform.inject_workspace_context do |state|
          state.user_data[:workspace_context] || context_data[:workspace_context]
        end,

        # Injects user-specific AI instructions and preferences
        ::RubyPi::Context::Transform.inject_user_preferences do |state|
          state.user_data[:user_preferences] || context_data[:user_preferences]
        end
      )
    end

    # Builds the conversation compaction configuration.
    # When the conversation exceeds max_tokens, older messages (beyond the
    # preserve window) are summarized by a fast model to maintain context
    # while staying within token limits.
    #
    # Configuration:
    # - max_tokens: 12,000 — triggers compaction when conversation exceeds this
    # - preserve_last_n: 6 — keeps the 6 most recent messages verbatim
    # - summary_model: the default Gemini model with Anthropic fallback so that a
    #   degraded Gemini does not crash compaction mid-conversation. The avatar's
    #   primary inference path uses the same fallback strategy (see #primary_model).
    #
    # @return [::RubyPi::Context::Compaction]
    def build_compaction
      config = ruby_pi_config

      summary_model = ::RubyPi::LLM::Fallback.new(
        primary: avatar_model(
          :gemini,
          ENV.fetch("AVATAR_GEMINI_MODEL", ModelCatalog.default_model(:gemini)),
          config: config,
          span_name: "avatar_compaction"
        ),
        fallback: avatar_model(
          :anthropic,
          ENV.fetch("AVATAR_ANTHROPIC_MODEL", ModelCatalog.default_model(:anthropic)),
          config: config,
          span_name: "avatar_compaction"
        ),
        config: config
      )

      ::RubyPi::Context::Compaction.new(
        max_tokens: 12_000,
        summary_model: summary_model,
        preserve_last_n: 6
      )
    end

    # Builds the tool registry using AvatarToolRegistry (Phase 2).
    # Returns a ::RubyPi::Tools::Registry loaded with all 35 tools defined
    # via the ruby-pi Tool.define DSL, scoped to the current user/workspace.
    #
    # @return [::RubyPi::Tools::Registry]
    def build_tool_registry(conversation)
      Ai::AvatarToolRegistry.registry_for(user: @user, workspace: @workspace,
                                          conversation: conversation, turn: @turn)
    end

    # Puts the exact text of any post prepared in this turn under the reply, so
    # the person confirms what they can read, not the model's account of it.
    def with_publish_preview(content, conversation)
      publishing = Ai::SocialPublishing.new(workspace: @workspace, user: @user,
                                            conversation: conversation, turn: @turn)
      notice = publishing.preview_notice
      return [content, nil] unless notice

      ["#{content}\n\n#{notice}", publishing]
    end

    # Normalizes ruby-pi tool execution result payloads for JSON serialization.
    # ruby-pi emits RubyPi::Tools::Result instances on :tool_execution_end; the
    # public SSE payload should be a plain hash for browser clients.
    #
    # @param result [Object]
    # @return [Hash, nil]
    def normalize_tool_result(result)
      return result.to_h if result.respond_to?(:to_h)
      return result if result.is_a?(Hash)

      nil
    end

    # Callback fired before each tool call — logs the tool name for observability.
    #
    # @param tool_call [Object] the tool call descriptor
    def log_tool_call_start(tool_call)
      Rails.logger.info("[Avatar] Calling tool: #{tool_call.name}")
      @tool_started_at&.[]=(tool_call_key(tool_call), monotonic)
    end

    def tool_call_key(tool_call)
      (tool_call.respond_to?(:id) && tool_call.id) || tool_call.name
    end

    def trace_tool_call(tool_call, result, success)
      started = @tool_started_at&.delete(tool_call_key(tool_call))
      output = result.respond_to?(:to_h) ? result.to_h : result
      failure = StandardError.new((result.respond_to?(:error) && result.error).to_s) unless success
      Ai::Observability.span(
        trace: @trace,
        name: tool_call.name,
        latency: started && (monotonic - started),
        input: (tool_call.arguments if tool_call.respond_to?(:arguments)),
        output: output,
        error: failure
      )
    end

    # Callback fired after each tool call — logs success/failure and persists
    # the tool message to the conversation for history.
    #
    # @param tool_call [Object] the tool call descriptor
    # @param result [Object] the tool execution result
    # @param conversation [AiConversation] the active conversation
    def handle_tool_call_end(tool_call, result, conversation)
      success = result.respond_to?(:success?) ? result.success? : true
      Rails.logger.info("[Avatar] Tool #{tool_call.name}: #{success ? "ok" : "error"}")
      trace_tool_call(tool_call, result, success)

      # Persist the tool execution as a message in the conversation
      conversation.ai_messages.create!(
        role: "tool",
        tool_name: tool_call.name,
        tool_input: tool_call.respond_to?(:arguments) ? tool_call.arguments : {},
        tool_result: result.respond_to?(:to_h) ? result.to_h : result
      )
    rescue StandardError => e
      Rails.logger.error("[Avatar] Failed to persist tool result: #{e.message}")
    end

    # Persists the agent's final response as an assistant message in the
    # conversation and logs token usage.
    #
    # @param conversation [AiConversation] the active conversation
    # @param result [Object] the agent's final result
    # @return [AiMessage] the persisted assistant message record
    def save_assistant_response(conversation, result)
      # Log agent errors so they surface in Fly.io logs for debugging.
      # Without this, errors (e.g. AuthenticationError from missing API keys)
      # are silently swallowed and the user only sees the generic fallback.
      # ruby-pi may return a non-success Result with no error attached when the
      # run was guillotined (e.g. max_iterations reached). Guard the nil-error
      # case so the log line itself doesn't raise NoMethodError on the happy
      # path of error reporting.
      if result.respond_to?(:success?) && !result.success?
        err = result.respond_to?(:error) ? result.error : nil
        stop_reason = result.respond_to?(:stop_reason) ? result.stop_reason : :unknown
        if err
          Rails.logger.error("[AvatarService] Agent run failed: #{err.class}: #{err.message}")
        else
          Rails.logger.error("[AvatarService] Agent run did not complete cleanly (stop_reason=#{stop_reason})")
        end
      end

      content = result.respond_to?(:content) ? result.content : result.to_s
      content = content.presence || generate_fallback_message(result)
      content, publishing = with_publish_preview(content, conversation)
      input_tokens = result_usage_value(result, :input_tokens)
      output_tokens = result_usage_value(result, :output_tokens)

      assistant_message = conversation.ai_messages.create!(
        role: "assistant",
        content: content,
        input_tokens: input_tokens,
        output_tokens: output_tokens
      )
      publishing&.preview_shown!

      # Log token usage for billing and observability
      log_usage(result)

      assistant_message
    end

    # Auto-generates a conversation title from the first user message if one
    # hasn't been set yet.
    #
    # @param conversation [AiConversation]
    def generate_title_if_needed(conversation)
      return unless conversation.ai_messages.where(role: "user").count == 1

      conversation.generate_title_from_first_message!
    rescue StandardError => e
      Rails.logger.error("[Avatar] Failed to generate title: #{e.message}")
    end

    # Generates a contextual fallback message when the agent result has no content.
    # If the result carries an error, includes actionable information rather than
    # a generic "try again" message. This is critical for surfacing configuration
    # issues (e.g. missing LLM API keys) that would otherwise be invisible.
    #
    # @param result [Object] the agent result (may carry an error)
    # @return [String] the fallback message
    def generate_fallback_message(result)
      if result.respond_to?(:error) && result.error
        user_facing_error_message(result.error)
      else
        "I'm sorry, I wasn't able to generate a response. Please try again."
      end
    end

    # Returns a user-facing error message appropriate for the error type.
    # Distinguishes between configuration errors (auth), transient failures
    # (rate limits, timeouts), and request errors (HTTP 400) so users see
    # actionable guidance instead of generic "try again" messages.
    #
    # @param error [Exception] the error to classify
    # @return [String] user-facing error message
    def user_facing_error_message(error)
      case error
      when RubyPi::AuthenticationError
        "I'm unable to respond right now due to an AI service configuration issue. " \
        "Please contact your workspace administrator to verify the API keys are set correctly."
      when RubyPi::RateLimitError
        "The AI service is temporarily overloaded. Please wait a moment and try again."
      when RubyPi::ApiError
        # Inspect the upstream response body for known operator-actionable
        # error patterns (billing, key revocation) before falling back to the
        # generic "message format issue" guidance, which was misleading
        # operators during the May 1 incident when the actual cause was a
        # zero-balance Anthropic account triggering 400s on every fallback.
        upstream_kind = classify_api_error(error)
        Rails.logger.error(
          "[AvatarService] Upstream LLM error (#{upstream_kind}). " \
          "Status: #{error.status_code}, Body: #{error.response_body&.truncate(500)}"
        )
        case upstream_kind
        when :billing
          "The AI service is unavailable due to a billing issue with the provider. " \
          "Please contact your workspace administrator."
        when :auth
          "I'm unable to respond right now due to an AI service authentication issue. " \
          "Please contact your workspace administrator to verify the API keys are set correctly."
        when :quota
          "The AI service has exceeded its usage quota for this period. " \
          "Please contact your workspace administrator."
        else
          if error.status_code == 400
            "I encountered an issue processing this conversation. " \
              "Please try starting a new conversation, or try again in a moment."
          elsif error.status_code && error.status_code >= 500
            "The AI service is experiencing issues. Please try again in a moment."
          else
            "I encountered an unexpected error communicating with the AI service. " \
              "Please try again."
          end
        end
      when RubyPi::TimeoutError
        "The AI service took too long to respond. Please try again."
      when RubyPi::ProviderError
        "The AI service encountered a provider error. Please try again in a moment."
      else
        "I'm sorry, I wasn't able to generate a response. Please try again."
      end
    end

    # Emits an optional voice event after the final assistant response has been
    # persisted. Ruby-pi v0.1.5 validates its built-in event list, so Olli-owned
    # voice delivery stays at the service/SSE layer instead of registering a
    # non-core :audio_chunk agent event.
    def emit_voice_chunk(content)
      return nil unless voice_enabled?
      return nil if content.blank?

      audio_data = ElevenLabsClient.new.synthesize(
        text: content,
        voice_id: ENV.fetch("ELEVENLABS_VOICE_ID", "21m00Tcm4TlvDq8ikWAM")
      )

      sse_event("audio_chunk", {
                  audio_base64: Base64.strict_encode64(audio_data),
                  mime_type: "audio/mpeg"
                })
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Voice synthesis failed: #{e.message}")
      nil
    end

    def voice_enabled?
      ENV.fetch("AVATAR_VOICE_ENABLED", "false") == "true" &&
        ENV["ELEVENLABS_API_KEY"].present?
    end

    def result_usage_value(result, key)
      return result.public_send(key) if result.respond_to?(key)

      return result.usage[key] || result.usage[key.to_s] if result.respond_to?(:usage) && result.usage.is_a?(Hash)

      nil
    end

    # Classifies an upstream RubyPi::ApiError by inspecting its response body
    # for operator-actionable error patterns. Returns one of:
    #   :billing  - provider account out of credits / billing problem
    #   :auth     - API key invalid, revoked, or missing scopes
    #   :quota    - per-account usage quota / rate limit exhausted (not transient)
    #   :other    - unrecognized 4xx/5xx; falls through to status-code branches
    #
    # Patterns are matched against the lowercased response body. New patterns
    # should be added here as they are observed in production logs.
    def classify_api_error(error)
      body = error.respond_to?(:response_body) ? error.response_body.to_s.downcase : ""
      return :other if body.empty?

      case body
      when /credit balance is too low/, /insufficient[_ ]?(credit|funds|balance)/, /billing/, /payment/
        :billing
      when /invalid[_ ]api[_ ]key/, /authentication[_ ]?(error|failed)/, /unauthorized/, /api key not valid/
        :auth
      when /quota/, /usage[_ ]?limit/, /resource[_ ]?exhausted/
        :quota
      else
        :other
      end
    end

    # Formats a Server-Sent Event string from a type and data payload.
    #
    # @param type [String] the event type (text_delta, tool_start, etc.)
    # @param data [Hash] the event payload
    # @return [String] SSE-formatted event string
    def sse_event(type, data)
      "data: #{JSON.generate({ type: type }.merge(data))}\n\n"
    end

    # Logs token usage to the AI usage tracking system for billing and
    # analytics dashboards.
    #
    # @param result [Object] the agent result containing token counts
    def log_usage(result)
      input_tokens = result_usage_value(result, :input_tokens)
      output_tokens = result_usage_value(result, :output_tokens)

      return unless input_tokens.present? || output_tokens.present?

      Ai::BaseService.new(config_prefix: "avatar").log_usage(
        user: @user,
        workspace: @workspace,
        feature: "avatar_chat",
        input_tokens: input_tokens || 0,
        output_tokens: output_tokens || 0
      )
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Failed to log usage: #{e.message}")
    end
  end
end
