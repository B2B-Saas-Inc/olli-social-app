# frozen_string_literal: true

module Api
  module V1
    class SupportTicketMessagesController < BaseController
      before_action :set_ticket

      # GET /api/v1/workspaces/:workspace_id/support_tickets/:support_ticket_id/messages
      def index
        messages = @ticket.support_ticket_messages.includes(:user).order(created_at: :asc)

        render json: {
          data: messages.map do |msg|
            {
              id: msg.id,
              type: "support_ticket_message",
              attributes: {
                body: msg.body,
                created_at: msg.created_at,
                user: {
                  id: msg.user.id,
                  display_name: msg.user.full_name,
                  email: msg.user.email
                }
              }
            }
          end
        }
      end

      # POST /api/v1/workspaces/:workspace_id/support_tickets/:support_ticket_id/messages
      def create
        message = @ticket.support_ticket_messages.build(
          user: current_user,
          body: params.require(:message).permit(:body)[:body]
        )

        if message.save
          # Notify ticket owner of new reply (unless the replier is the owner)
          notify_ticket_owner_of_reply(message)

          render json: {
            data: {
              id: message.id,
              type: "support_ticket_message",
              attributes: {
                body: message.body,
                created_at: message.created_at
              }
            }
          }, status: :created
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Message creation failed.",
              details: message.errors.full_messages
            }
          }, status: :unprocessable_entity
        end
      end

      private

      def set_ticket
        @ticket = current_workspace.support_tickets.find(params[:support_ticket_id])
      end

      def notify_ticket_owner_of_reply(message)
        return if message.user_id == @ticket.user_id

        NotificationService.new(workspace: current_workspace).notify(
          user: @ticket.user,
          title: "New Reply on Your Support Ticket",
          notification_type: "support_ticket_reply",
          body: "#{current_user.display_name || 'Support'} replied to: #{@ticket.subject}",
          link: "/support/#{@ticket.id}",
          metadata: {
            ticket_id: @ticket.id,
            message_id: message.id,
            replier_id: current_user.id
          }
        )
      rescue StandardError => e
        Rails.logger.error("[SupportTicketMessages] Failed to notify ticket owner: #{e.message}")
      end
    end
  end
end
