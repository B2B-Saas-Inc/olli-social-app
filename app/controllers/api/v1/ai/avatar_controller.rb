# frozen_string_literal: true

# Controller: Ai::AvatarController
# Handles AI avatar chat conversations with both synchronous and streaming
# (Server-Sent Events) interfaces.
#
# Endpoints:
#   POST   /api/v1/workspaces/:workspace_id/ai/avatar/chat           — synchronous chat
#   GET    /api/v1/workspaces/:workspace_id/ai/avatar/chat_stream     — SSE streaming chat
#   GET    /api/v1/workspaces/:workspace_id/ai/avatar/conversations   — list conversations
#   GET    /api/v1/workspaces/:workspace_id/ai/avatar/conversations/:id — show conversation
#   DELETE /api/v1/workspaces/:workspace_id/ai/avatar/conversations/:id — delete conversation
#
# Authorization: workspace membership via Pundit policies.
module Api
  module V1
    module Ai
      class AvatarController < BaseController
        # ActionController::Live enables streaming responses via response.stream.
        # Required for the SSE chat_stream endpoint.
        include ActionController::Live

        # Plans without avatar chat (Free) are refused before any turn is saved
        # or any model is called.
        require_feature :avatar_chat

        CLIENT_TURN_ID = /\A[A-Za-z0-9_-]{8,64}\z/

        rescue_from UsageEnforcementService::QuotaExceededError do |e|
          render json: { error: "ai_quota_exceeded", message: e.message }, status: :too_many_requests
        end

        # Skip policy_scope — avatar actions are not standard resource listings
        skip_after_action :verify_policy_scoped

        # POST /api/v1/workspaces/:workspace_id/ai/avatar/chat
        #
        # Synchronous (non-streaming) chat endpoint. Sends a message to the Olli
        # avatar agent and returns the complete response once generation finishes.
        # This is the original endpoint preserved for backward compatibility.
        #
        # Params:
        #   message          [String]  (required) the user's message text
        #   conversation_id  [String]  (optional) UUID of an existing conversation
        #   client_turn_id   [String]  (optional) the client's id for this turn; a
        #                              retry with the same id reuses the saved prompt
        #                              and returns its reply if one was recorded
        #
        # Returns:
        #   { data: { message: AiMessage, conversation: AiConversation } }
        def chat
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

          client_turn_id = params[:client_turn_id].presence
          if client_turn_id && !CLIENT_TURN_ID.match?(client_turn_id.to_s)
            return render_error("client_turn_id is not valid.", status: :unprocessable_entity)
          end

          service = ::Ai::AvatarService.new(
            workspace: current_workspace,
            user: current_user
          )

          result = service.chat(
            conversation_id: params[:conversation_id],
            message: params.require(:message),
            client_turn_id: client_turn_id
          )

          render json: { data: result }
        end

        # GET /api/v1/workspaces/:workspace_id/ai/avatar/chat_stream
        #
        # Server-Sent Events (SSE) streaming endpoint for avatar chat.
        # Streams incremental text deltas, tool execution events, audio chunks
        # from optional ElevenLabs voice synthesis, provider fallback notices,
        # compaction notices, and the final response as SSE events.
        # Guarded by the AVATAR_STREAMING_ENABLED feature flag.
        #
        # Params:
        #   message          [String]  (required) the user's message text
        #   conversation_id  [String]  (optional) UUID of an existing conversation
        #
        # SSE event types:
        #   text_delta   — { content: "..." } — incremental text token
        #   tool_start   — { tool: "tool_name", arguments: {...} } — tool invocation started
        #   tool_end     — { tool: "tool_name", success: true/false, result: {...}, duration_ms: 123 } — tool completed
        #   provider_fallback — { failed_provider, fallback_provider } — clear partial text and continue
        #   compaction — { dropped_count } — long context summarized
        #   done         — { content: "...", conversation_id: "..." } — final response (UI may finalize)
        #   audio_chunk  — { audio_base64: "...", mime_type: "audio/mpeg" } — optional ElevenLabs TTS audio,
        #                  emitted AFTER done so the UI does not stall on TTS latency
        #   error        — { message: "..." } — error during generation
        def chat_stream
          # Authorize before the feature flag guard so Pundit's verify_authorized
          # after_action never raises — even on the early-return path.
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

          # Feature flag guard — return 404 when streaming is disabled so the
          # frontend falls back to the synchronous POST endpoint.
          unless AVATAR_STREAMING_ENABLED
            head :not_found
            return
          end

          message = params.require(:message)
          conversation_id = params[:conversation_id]

          # Set SSE response headers for streaming
          response.headers["Content-Type"] = "text/event-stream"
          response.headers["Cache-Control"] = "no-cache"
          response.headers["X-Accel-Buffering"] = "no" # Disable nginx buffering
          response.headers["Connection"] = "keep-alive"

          service = ::Ai::AvatarService.new(
            workspace: current_workspace,
            user: current_user
          )

          # Stream events to the client as they arrive from the agent
          service.chat_stream(
            conversation_id: conversation_id,
            message: message
          ) do |event|
            response.stream.write(event)
          end
        rescue ActionController::Live::ClientDisconnected
          # Client disconnected mid-stream — this is normal behavior (e.g. user
          # navigated away or closed the tab). Log at debug level only.
          Rails.logger.debug("[AvatarController] Client disconnected from SSE stream")
        rescue StandardError => e
          # Unexpected error — log and attempt to send an error event to the client
          Rails.logger.error("[AvatarController] Stream error: #{e.message}")
          Rails.error.report(e, handled: true, context: { user_id: current_user&.id, feature: "avatar_chat" })
          begin
            response.stream.write("data: #{JSON.generate({ type: "error", message: e.message })}\n\n")
          rescue IOError
            # Stream already closed — nothing more we can do
          end
        ensure
          # Always close the stream to release the connection
          response.stream.close
        end

        # GET /api/v1/workspaces/:workspace_id/ai/avatar/conversations
        #
        # Lists the current user's avatar conversations for this workspace,
        # ordered by most recently updated. Returns up to 50 conversations.
        #
        # Returns:
        #   { data: [{ id, title, updated_at }, ...] }
        def conversations
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

          convos = visible_conversations.order(updated_at: :desc).limit(50)

          render json: { data: convos.map { |c| serialize_conversation(c) } }
        end

        # GET /api/v1/workspaces/:workspace_id/ai/avatar/conversations/:id
        #
        # Retrieves a single conversation with its full message history.
        #
        # Params:
        #   id [String] (required) UUID of the conversation
        #
        # Returns:
        #   { data: { id, title, updated_at, messages: [...] } }
        def show_conversation
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

          conversation = visible_conversations.find(params[:id])

          render json: { data: serialize_conversation(conversation, include_messages: true) }
        end

        # DELETE /api/v1/workspaces/:workspace_id/ai/avatar/conversations/:id
        #
        # Deletes a conversation and all its associated messages.
        #
        # Params:
        #   id [String] (required) UUID of the conversation
        #
        # Returns:
        #   { message: "Conversation deleted." }
        def destroy_conversation
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

          conversation = visible_conversations.find(params[:id])
          conversation.destroy!

          render json: { message: "Conversation deleted." }
        end

        private

        # The same user, workspace, status and retention scope for list, open
        # and delete, so a thread hidden from History cannot be opened by ID.
        def visible_conversations
          ::Ai::ConversationService.new(workspace: current_workspace, user: current_user).visible_conversations
        end

        # Serializes a conversation record for JSON response.
        #
        # @param conversation [AiConversation] the conversation to serialize
        # @param include_messages [Boolean] whether to include the full message history
        # @return [Hash] serialized conversation data
        def serialize_conversation(conversation, include_messages: false)
          data = {
            id: conversation.id,
            title: conversation.title,
            updated_at: conversation.updated_at
          }

          data[:messages] = conversation.ai_messages.order(:created_at).map { |m| serialize_message(m) } if include_messages

          data
        end

        # Serializes an AI message for JSON response.
        #
        # @param message [AiMessage] the message to serialize
        # @return [Hash] serialized message data
        def serialize_message(message)
          {
            id: message.id,
            role: message.role,
            content: message.content,
            tool_name: message.tool_name,
            outcome: (tool_outcome(message) if message.tool_message?),
            agent_run_id: (agent_run_id(message) if message.tool_name == ::Ai::AvatarAgentTools::DELEGATE),
            created_at: message.created_at
          }.compact
        end

        # The writer agents run a write_posts_with_agents call started, for its
        # progress card. Only the id is sent, like the outcome below.
        def agent_run_id(message)
          ::Ai::AvatarAgentTools.started_run_id(message.tool_result)
        end

        # A tool's recorded result, reduced to whether it worked. The raw result
        # can hold workspace data the card does not need, so it is not sent.
        # "unknown" when nothing says either way, rather than claiming success.
        def tool_outcome(message)
          result = message.tool_result
          success = result.is_a?(Hash) ? result.fetch("success", result[:success]) : nil
          case success
          when true then "succeeded"
          when false then "failed"
          else "unknown"
          end
        end
      end
    end
  end
end
