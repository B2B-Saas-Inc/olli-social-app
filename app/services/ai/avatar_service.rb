# frozen_string_literal: true

module Ai
  class AvatarService
    SYSTEM_PROMPT = <<~PROMPT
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

    MAX_TOOL_ITERATIONS = 5
    MAX_CONTEXT_MESSAGES = 50

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
      @ai_service = Ai::BaseService.new
    end

    def chat(conversation_id:, message:)
      conversation = find_or_create_conversation(conversation_id)

      # Add user message
      conversation.ai_messages.create!(role: "user", content: message)

      # Generate title from first user message
      conversation.generate_title_from_first_message! if conversation.ai_messages.where(role: "user").count == 1

      # Build message history for context
      messages = build_messages(conversation)

      # Call AI with tool use (iterative loop)
      response = call_with_tools(messages)

      iteration = 0
      while response[:tool_calls].present? && iteration < MAX_TOOL_ITERATIONS
        iteration += 1
        tool_results = execute_tools(response[:tool_calls], conversation)
        response = continue_with_tool_results(messages, response, tool_results)
      end

      # Save assistant response
      assistant_message = conversation.ai_messages.create!(
        role: "assistant",
        content: response[:content],
        input_tokens: response[:input_tokens],
        output_tokens: response[:output_tokens]
      )

      # Log usage
      log_usage(response)

      {
        message: assistant_message,
        conversation: conversation
      }
    end

    private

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

    def build_messages(conversation)
      history = conversation.ai_messages
        .chronological
        .last(MAX_CONTEXT_MESSAGES)

      messages = [{ role: "system", content: SYSTEM_PROMPT }]

      history.each do |msg|
        case msg.role
        when "user"
          messages << { role: "user", content: msg.content }
        when "assistant"
          messages << { role: "assistant", content: msg.content }
        when "tool"
          messages << {
            role: "tool",
            tool_name: msg.tool_name,
            content: msg.tool_result.to_json
          }
        end
      end

      messages
    end

    def avatar_tools
      @avatar_tools ||= Ai::AvatarTools.new(workspace: @workspace, user: @user)
    end

    def call_with_tools(messages)
      @ai_service.with_fallback do |provider|
        provider.generate_with_tools(
          messages: messages,
          tools: avatar_tools.tool_definitions,
          system_prompt: SYSTEM_PROMPT
        )
      end
    rescue NoMethodError
      # Fallback if provider doesn't support generate_with_tools yet
      user_message = messages.reverse.find { |m| m[:role] == "user" }
      content = @ai_service.provider_service.generate_text(
        prompt: user_message&.dig(:content) || messages.last[:content],
        system_prompt: SYSTEM_PROMPT
      )
      { content: content, tool_calls: [], input_tokens: 0, output_tokens: 0 }
    end

    def execute_tools(tool_calls, conversation)
      tool_calls.map do |tool_call|
        result = avatar_tools.execute(tool_call[:name], tool_call[:input] || {})

        # Persist tool message
        conversation.ai_messages.create!(
          role: "tool",
          tool_name: tool_call[:name],
          tool_input: tool_call[:input],
          tool_result: result
        )

        { tool_name: tool_call[:name], result: result }
      end
    end

    def continue_with_tool_results(messages, previous_response, tool_results)
      # Append assistant message with tool calls
      messages << { role: "assistant", content: previous_response[:content], tool_calls: previous_response[:tool_calls] }

      # Append each tool result
      tool_results.each do |tr|
        messages << { role: "tool", tool_name: tr[:tool_name], content: tr[:result].to_json }
      end

      call_with_tools(messages)
    end

    def log_usage(response)
      return unless response[:input_tokens].present? || response[:output_tokens].present?

      @ai_service.send(:log_usage,
        user: @user,
        workspace: @workspace,
        feature: "avatar_chat",
        input_tokens: response[:input_tokens] || 0,
        output_tokens: response[:output_tokens] || 0
      )
    rescue StandardError => e
      Rails.logger.error("[AvatarService] Failed to log usage: #{e.message}")
    end
  end
end

