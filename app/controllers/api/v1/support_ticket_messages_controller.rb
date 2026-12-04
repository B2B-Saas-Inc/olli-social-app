# frozen_string_literal: true

# Controller: SupportTicketMessagesController
# Manages messages within support tickets.
# Authorized via the parent support ticket's policy.
module Api
  module V1
    class SupportTicketMessagesController < BaseController
      # Open like the tickets themselves, so that replies can be read and
      # answered whatever the billing status.
      skip_before_action :enforce_active_subscription

      before_action :set_ticket

      # Skip policy_scope - messages are scoped by ticket, not standalone
      skip_after_action :verify_policy_scoped

      # GET /api/v1/workspaces/:workspace_id/support_tickets/:support_ticket_id/messages
      # Lists all messages for a support ticket.
      def index
        authorize @ticket, :show?, policy_class: SupportTicketPolicy
        messages = @ticket.support_ticket_messages.includes(:user).order(created_at: :asc)
        render json: { data: messages.map { |m| serialize_message(m) } }
      end

      # POST /api/v1/workspaces/:workspace_id/support_tickets/:support_ticket_id/messages
      # Creates a new message on the support ticket.
      def create
        authorize @ticket, :update?, policy_class: SupportTicketPolicy
        message = @ticket.support_ticket_messages.build(
          user: current_user,
          body: params.require(:body)
        )

        if message.save
          render json: { data: serialize_message(message) }, status: :created
        else
          render json: {
            error: { code: "unprocessable_entity", message: "Failed to create message.", details: message.errors.full_messages }
          }, status: :unprocessable_content
        end
      end

      private

      def set_ticket
        @ticket = current_workspace.support_tickets.find(params[:support_ticket_id])
      end

      def serialize_message(message)
        {
          id: message.id, type: "support_ticket_message",
          attributes: {
            body: message.body,
            user_id: message.user_id,
            user_name: message.user&.display_name || message.user&.email,
            created_at: message.created_at
          }
        }
      end
    end
  end
end
