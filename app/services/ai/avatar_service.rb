# frozen_string_literal: true

require "ruby_pi"

module Ai
  # AvatarService — AI avatar agent powered by the ruby-pi harness.
  #
  # Wraps ::RubyPi::Agent to provide both streaming (SSE) and non-streaming chat
  # interfaces for the Olli avatar. The agent executes a think-act-observe loop,
  # calling workspace tools (campaigns, drafts, analytics, etc.) as needed to
  # fulfill user requests.
  #
  # Tools are loaded from Ai::AvatarToolRegistry, which defines all 34 tools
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
  # - ElevenLabsVoiceExtension registered on the agent for TTS via ElevenLabs
  # - audio_chunk SSE events delivered to frontend for voice playback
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

      Provide specific, data-driven insights when discussing analytics or performance.
    PROMPT

    # Maximum tool-call iterations the agent will perform per request before
    # returning a final answer. Prevents runaway loops.
    MAX_TOOL_ITERATIONS = 10

    # Maximum number of conversation messages included in the context window.
    # Older messages are trimmed to stay within token budgets.
    MAX_CONTEXT_MESSAGES = 50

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
    #   - audio_chunk — base64-encoded MP3 audio from ElevenLabs voice synthesis
    #   - done        — final assembled response content
    #   - error       — an error occurred during generation
    #
    # @param conversation_id [String, nil] existing conversation UUID, or nil for new
    # @param message [String] the user's input message
    # @yield [String] SSE-formatted event string ("data: {...}\n\n")
    def chat_stream(conversation_id:, message:, &block)
      return unless block_given?

      conversation = find_or_create_conversation(conversation_id)

      # Build prior conversation context before persisting the current message.
      # RubyPi::Agent#run appends the current prompt to state, so including the
      # just-created user row here would duplicate the current turn.
      messages = build_messages(conversation)

      # Persist the incoming user message
      conversation.ai_messages.create!(role: "user", content: message)

      # Auto-generate a title from the first user message in the conversation
      generate_title_if_needed(conversation)

      # Construct the ruby-pi agent with streaming event subscriptions
      agent = build_agent(messages: messages, conversation: conversation, &block)

      # Execute the agent loop — events fire via subscriptions above
      result = agent.run(message)

      # Persist the final assistant response
      assistant_message = save_assistant_response(conversation, result)

      # Yield the final "done" event with complete content
      yield sse_event("done", {
        content: assistant_message.content,
        conversation_id: conversation.id
      })
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Streaming error: #{e.class}: #{e.message}\n#{e.backtrace&.first(5)&.join("\n")}")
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
    # @return [Hash] { message: AiMessage, conversation: AiConversation }
    def chat(conversation_id:, message:)
      conversation = find_or_create_conversation(conversation_id)

      # Build prior conversation context before persisting the current message.
      # RubyPi::Agent#run appends the current prompt to state, so including the
      # just-created user row here would duplicate the current turn.
      messages = build_messages(conversation)

      # Persist the incoming user message
      conversation.ai_messages.create!(role: "user", content: message)

      # Auto-generate a title from the first user message
      generate_title_if_needed(conversation)

      # Build the agent (no streaming subscriptions)
      agent = build_agent(messages: messages, conversation: conversation)

      # Execute the agent loop synchronously
      result = agent.run(message)

      # Persist and return the assistant response
      assistant_message = save_assistant_response(conversation, result)

      {
        message: assistant_message,
        conversation: conversation
      }
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Chat error: #{e.class}: #{e.message}\n#{e.backtrace&.first(5)&.join("\n")}")
      raise
    end

    private

    # Finds an existing conversation by ID or creates a new one scoped to the
    # current workspace and user.
    #
    # @param conversation_id [String, nil] UUID of an existing conversation
    # @return [AiConversation]
    def find_or_create_conversation(conversation_id)
      if conversation_id.present?
        @workspace.ai_conversations
          .where(user: @user)
          .active
          .find(conversation_id)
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
    # @param conversation [AiConversation]
    # @return [Array<Hash>] messages in ruby-pi internal format
    def build_messages(conversation)
      history = conversation.ai_messages
        .chronological
        .last(MAX_CONTEXT_MESSAGES)

      # Exclude the most recent user message — agent.run(message) adds it
      # to state automatically, so including it here would duplicate it in
      # the LLM context window and create consecutive user-role messages.
      if history.last&.role == "user"
        history = history[0...-1]
      end

      # NOTE: The system prompt is NOT included here. It is passed separately
      # via Agent.new(system_prompt:) and prepended by the agent's Loop before
      # each LLM call (Loop#build_llm_messages). Including it here would
      # cause it to appear twice in the messages array.
      messages = []

      history.each do |msg|
        case msg.role
        when "user"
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
    # that text deltas, tool start/end, audio chunks, and errors are yielded
    # as SSE events.
    #
    # Phase 5: Registers the ElevenLabsVoiceExtension when voice is enabled,
    # allowing automatic TTS synthesis on agent_end events.
    #
    # @param messages [Array<Hash>] pre-built conversation messages
    # @param conversation [AiConversation] the active conversation record
    # @yield [String] optional SSE event string (only in streaming mode)
    # @return [::RubyPi::Agent]
    def build_agent(messages:, conversation:, &block)
      agent = ::RubyPi::Agent.new(
        system_prompt: build_enriched_system_prompt,
        model: primary_model,
        tools: build_tool_registry,
        max_iterations: MAX_TOOL_ITERATIONS,
        transform_context: build_transform,
        compaction: build_compaction,
        before_tool_call: method(:log_tool_call_start),
        after_tool_call: ->(tc, result) { handle_tool_call_end(tc, result, conversation) },
        user_data: { workspace: @workspace, user: @user }
      )

      # Seed prior conversation history into RubyPi state. RubyPi v0.1.2's
      # State supports messages= even before Agent.new accepts messages:, so
      # this keeps the app compatible with the currently locked dependency while
      # still enabling cross-request conversation replay.
      agent.state.messages = messages if messages.any?

      # Phase 5: Register voice extension if enabled.
      # The extension auto-subscribes to :agent_end events and handles
      # synthesis in a background thread to avoid blocking the SSE stream.
      agent.use(ElevenLabsVoiceExtension) if ElevenLabsVoiceExtension.enabled?

      # Register streaming event subscriptions when a block is provided
      if block_given?
        register_streaming_events(agent, &block)
      end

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
      ::RubyPi::LLM::Fallback.new(
        primary: ::RubyPi::LLM.model(
          :gemini,
          ENV.fetch("AVATAR_GEMINI_MODEL", "gemini-2.0-flash")
        ),
        fallback: ::RubyPi::LLM.model(
          :anthropic,
          ENV.fetch("AVATAR_ANTHROPIC_MODEL", "claude-3-5-sonnet-20241022")
        )
      )
    end

    # Registers SSE streaming event subscriptions on the agent.
    #
    # Each event type maps to an SSE event that the controller streams to the
    # client via ActionController::Live.
    #
    # Phase 5: Includes audio_chunk handler for ElevenLabs voice synthesis events.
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
        block.call(sse_event("tool_start", { tool: data[:tool_name] }))
      end

      # Fired when a tool execution completes
      agent.on(:tool_execution_end) do |data|
        block.call(sse_event("tool_end", {
          tool: data[:tool_name],
          success: data[:success]
        }))
      end

      # Phase 5: Fired when ElevenLabsVoiceExtension emits audio after TTS synthesis.
      # Delivers base64-encoded MP3 audio to the frontend via SSE for playback.
      agent.on(:audio_chunk) do |data|
        block.call(sse_event("audio_chunk", {
          audio_base64: data[:audio_base64],
          mime_type: data[:mime_type]
        }))
      end

      # Fired when an unrecoverable error occurs during generation
      agent.on(:error) do |data|
        block.call(sse_event("error", { message: user_facing_error_message(data[:error]) }))
      end
    end

    # Builds the system prompt enriched with workspace context.
    # Appends the workspace context block after the base system prompt
    # so the LLM has full awareness of the workspace environment.
    #
    # @return [String]
    def build_enriched_system_prompt
      base_prompt = resolved_system_prompt
      context_block = Ai::AvatarContextService.new(
        user: @user,
        workspace: @workspace
      ).build[:workspace_context]

      if context_block.present?
        "#{base_prompt}\n\n---\n\n#{context_block}"
      else
        base_prompt
      end
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Failed to enrich system prompt: #{e.message}")
      resolved_system_prompt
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
    def build_transform
      # Pre-build context once so it is not re-fetched on every LLM call
      context_data = Ai::AvatarContextService.new(user: @user, workspace: @workspace).build

      ::RubyPi::Context::Transform.compose(
        # Injects the current date/time so the model knows "today"
        ::RubyPi::Context::Transform.inject_datetime,

        # Injects workspace-specific context (name, plan, member count, etc.)
        ::RubyPi::Context::Transform.inject_workspace_context { |_state| context_data[:workspace_context] },

        # Injects user-specific AI instructions and preferences
        ::RubyPi::Context::Transform.inject_user_preferences { |_state| context_data[:user_preferences] }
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
    # - summary_model: gemini-2.0-flash — fast, cost-effective model for summaries
    #
    # @return [::RubyPi::Context::Compaction]
    def build_compaction
      ::RubyPi::Context::Compaction.new(
        max_tokens: 12_000,
        summary_model: ::RubyPi::LLM.model(:gemini, ENV.fetch("AVATAR_GEMINI_MODEL", "gemini-2.0-flash")),
        preserve_last_n: 6
      )
    end

    # Builds the tool registry using AvatarToolRegistry (Phase 2).
    # Returns a ::RubyPi::Tools::Registry loaded with all 34 tools defined
    # via the ruby-pi Tool.define DSL, scoped to the current user/workspace.
    #
    # @return [::RubyPi::Tools::Registry]
    def build_tool_registry
      Ai::AvatarToolRegistry.registry_for(user: @user, workspace: @workspace)
    end

    # Callback fired before each tool call — logs the tool name for observability.
    #
    # @param tool_call [Object] the tool call descriptor
    def log_tool_call_start(tool_call)
      Rails.logger.info("[Avatar] Calling tool: #{tool_call.name}")
    end

    # Callback fired after each tool call — logs success/failure and persists
    # the tool message to the conversation for history.
    #
    # @param tool_call [Object] the tool call descriptor
    # @param result [Object] the tool execution result
    # @param conversation [AiConversation] the active conversation
    def handle_tool_call_end(tool_call, result, conversation)
      success = result.respond_to?(:success?) ? result.success? : true
      Rails.logger.info("[Avatar] Tool #{tool_call.name}: #{success ? 'ok' : 'error'}")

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
      if result.respond_to?(:success?) && !result.success? && result.respond_to?(:error)
        Rails.logger.error(
          "[AvatarService] Agent run failed: #{result.error.class}: #{result.error.message}"
        )
      end

      content = result.respond_to?(:content) ? result.content : result.to_s
      content = content.presence || generate_fallback_message(result)
      input_tokens = result.respond_to?(:input_tokens) ? result.input_tokens : nil
      output_tokens = result.respond_to?(:output_tokens) ? result.output_tokens : nil

      assistant_message = conversation.ai_messages.create!(
        role: "assistant",
        content: content,
        input_tokens: input_tokens,
        output_tokens: output_tokens
      )

      # Log token usage for billing and observability
      log_usage(result, conversation)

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
        error = result.error
        case error
        when RubyPi::AuthenticationError
          "Something went wrong processing your request. Please try again."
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
        if error.status_code == 400
          Rails.logger.error(
            "[AvatarService] LLM API 400 error — possible message format issue. " \
            "Status: #{error.status_code}, Body: #{error.response_body&.truncate(500)}"
          )
          "I encountered an issue processing this conversation. " \
          "Please try starting a new conversation, or try again in a moment."
        elsif error.status_code && error.status_code >= 500
          "The AI service is experiencing issues. Please try again in a moment."
        else
          "I encountered an unexpected error communicating with the AI service. " \
          "Please try again."
        end
      when RubyPi::TimeoutError
        "The AI service took too long to respond. Please try again."
      when RubyPi::ProviderError
        "The AI service encountered a provider error. Please try again in a moment."
      else
        "I'm sorry, I wasn't able to generate a response. Please try again."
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
    # @param conversation [AiConversation] the active conversation
    def log_usage(result, conversation)
      input_tokens = result.respond_to?(:input_tokens) ? result.input_tokens : 0
      output_tokens = result.respond_to?(:output_tokens) ? result.output_tokens : 0

      return unless input_tokens.present? || output_tokens.present?

      Ai::BaseService.new(config_prefix: "avatar").log_usage(
        user: @user,
        workspace: @workspace,
        feature: "avatar_chat",
        input_tokens: input_tokens || 0,
        output_tokens: output_tokens || 0,
        trace_id: conversation.id.to_s
      )
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Failed to log usage: #{e.message}")
    end
  end
end
