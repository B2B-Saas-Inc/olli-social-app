# frozen_string_literal: true

# Controller: Ai::AvatarController
# Handles AI avatar chat conversations.
# Authorized via workspace membership.
module Api
  module V1
    module Ai
      class AvatarController < BaseController
        before_action :set_current_workspace
        before_action :check_avatar_access!

        # Skip policy_scope - avatar actions are not standard resource listings
        skip_after_action :verify_policy_scoped

        # POST /api/v1/workspaces/:workspace_id/ai/avatar/chat
        def chat
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          service = ::Ai::AvatarService.new(workspace: current_workspace, user: current_user)
          result = service.chat(
            conversation_id: params[:conversation_id],
            message: params.require(:message)
          )
          render json: { data: result }
        end

        # GET /api/v1/workspaces/:workspace_id/ai/avatar/conversations
        def conversations
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          convos = current_user.avatar_conversations
            .where(workspace: current_workspace)
            .order(updated_at: :desc)
            .limit(50)
          render json: { data: convos.map { |c| serialize_conversation(c) } }
        end

        # GET /api/v1/workspaces/:workspace_id/ai/avatar/conversations/:id
        def show_conversation
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          conversation = current_user.avatar_conversations.find(params[:id])
          render json: { data: serialize_conversation(conversation, include_messages: true) }
        end

        # DELETE /api/v1/workspaces/:workspace_id/ai/avatar/conversations/:id
        def destroy_conversation
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          conversation = current_user.avatar_conversations.find(params[:id])
          conversation.destroy!
          render json: { message: "Conversation deleted." }
        end

        private

        def check_avatar_access!
          # Avatar access check - placeholder
        end

        def serialize_conversation(conversation, include_messages: false)
          data = { id: conversation.id, title: conversation.title, updated_at: conversation.updated_at }
          data[:messages] = conversation.messages.order(:created_at) if include_messages
          data
        end
      end
    end
  end
end
