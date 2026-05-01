module Api
  module V1
    class SupportTicketsController < BaseController
      # Support must be accessible without an active subscription
      # so users can reach out for help regardless of billing status.
      skip_before_action :enforce_active_subscription

      before_action :set_ticket, only: %i[show update]

      # Skip policy_scope — tickets are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/support_tickets
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        tickets = current_workspace.support_tickets.includes(:user)

        # Non-admins only see their own tickets
        tickets = tickets.by_user(current_user.id) unless current_membership&.role_admin? || current_user.superadmin?

        tickets = tickets.by_status(params[:status]) if params[:status].present?
        tickets = tickets.order(created_at: :desc)

        render_paginated(tickets, SupportTicketSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/support_tickets/:id
      def show
        authorize @ticket
        render_resource(@ticket, SupportTicketSerializer, include: %i[user messages])
      end

      # POST /api/v1/workspaces/:workspace_id/support_tickets
      def create
        ticket = current_workspace.support_tickets.build(ticket_params)
        ticket.user = current_user
        authorize ticket

        if ticket.save
          # Create initial message if body provided
          if ticket_body_param.present?
            ticket.support_ticket_messages.create!(
              user: current_user,
              body: ticket_body_param
            )
          end

          render_resource(ticket, SupportTicketSerializer, status: :created)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Ticket creation failed.",
              details: ticket.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/support_tickets/:id
      def update
        authorize @ticket

        if @ticket.update(ticket_update_params)
          render_resource(@ticket, SupportTicketSerializer)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Update failed.",
              details: @ticket.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      private

      def set_ticket
        @ticket = current_workspace.support_tickets.find(params[:id])
      end

      def ticket_params
        params.require(:support_ticket).permit(:subject)
      end

      def ticket_body_param
        params.require(:support_ticket).permit(:body)[:body]
      end

      def ticket_update_params
        params.require(:support_ticket).permit(:status)
      end
    end
  end
end
