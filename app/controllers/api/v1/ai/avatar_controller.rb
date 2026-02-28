# frozen_string_literal: true

module Api
  module V1
    module Ai
      class AvatarController < BaseController
        before_action :set_current_workspace
        before_action :check_avatar_access!

        # POST /api/v1/workspaces/:workspace_id/ai/avatar/chat
        def chat
          service = ::Ai::AvatarService.new(workspace: current_workspace, user: current_user)

          result = service.chat(
            conversation_id: params[:conversation_id],
            message: params.require(:message)
          )

          render json: {
            data: {
              message: serialize_message(result[:message]),
              conversation: serialize_conversation_summary(result[:conversation])
            }
          }, status: :ok
        end

        # GET /api/v1/workspaces/:workspace_id/ai/avatar/conversations
        def conversations
          service = ::Ai::ConversationService.new(workspace: current_workspace, user: current_user)

          conversations_list = service.list_conversations(
            page: params.fetch(:page, 1).to_i,
            per_page: [params.fetch(:per_page, 20).to_i, 50].min
          )

          render json: { data: { conversations: conversations_list } }, status: :ok
        end

        # GET /api/v1/workspaces/:workspace_id/ai/avatar/conversations/:id
        def show_conversation
          service = ::Ai::ConversationService.new(workspace: current_workspace, user: current_user)
          conversation = service.get_conversation(id: params[:id])

          render json: { data: { conversation: conversation } }, status: :ok
        end

        # DELETE /api/v1/workspaces/:workspace_id/ai/avatar/conversations/:id
        def destroy_conversation
          service = ::Ai::ConversationService.new(workspace: current_workspace, user: current_user)
          service.delete_conversation(id: params[:id])

          head :no_content
        end

        private

        def check_avatar_access!
          enforcement = UsageEnforcementService.new(current_workspace)
          enforcement.check_feature_access!(:avatar_chat)
        rescue UsageEnforcementService::FeatureNotAvailableError => e
          render json: {
            error: { code: "feature_not_available", message: e.message }
          }, status: :payment_required
        end

        def serialize_message(message)
          {
            id: message.id,
            role: message.role,
            content: message.content,
            input_tokens: message.input_tokens,
            output_tokens: message.output_tokens,
            created_at: message.created_at
          }
        end

        def serialize_conversation_summary(conversation)
          {
            id: conversation.id,
            title: conversation.title,
            status: conversation.status,
            message_count: conversation.message_count,
            created_at: conversation.created_at,
            updated_at: conversation.updated_at
          }
        end

        rescue_from ::Ai::BaseService::QuotaExceededError do |e|
          render json: {
            error: { code: "quota_exceeded", message: e.message }
          }, status: :payment_required
        end

        rescue_from ::Ai::BaseService::ProviderError do |e|
          Rails.logger.error("[Avatar] Provider error: #{e.message}")
          render json: {
            error: { code: "ai_provider_error", message: "AI service is temporarily unavailable. Please try again." }
          }, status: :service_unavailable
        end
      end
    end
  end
end

