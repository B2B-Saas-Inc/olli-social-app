# frozen_string_literal: true

module Api
  module V1
    module Admin
      class SupportTicketsController < BaseController
        before_action :require_superadmin!
        before_action :set_ticket, only: [:show, :update, :reply]
        skip_before_action :set_current_workspace

        # GET /api/v1/admin/support_tickets
        def index
          tickets = SupportTicket.includes(:user, :workspace, :support_ticket_messages)

          tickets = tickets.by_status(params[:status]) if params[:status].present?
          tickets = tickets.where(priority: params[:priority].to_i) if params[:priority].present?
          tickets = tickets.where(workspace_id: params[:workspace_id]) if params[:workspace_id].present?
          tickets = tickets.where(assigned_to_id: params[:assigned_to]) if params[:assigned_to].present?

          if params[:q].present?
            search_term = "%#{SupportTicket.sanitize_sql_like(params[:q])}%"
            tickets = tickets.where("subject ILIKE ?", search_term)
          end

          tickets = tickets.order(created_at: :desc)

          pagy, records = paginate(tickets)

          ticket_data = records.map do |ticket|
            {
              id: ticket.id,
              type: "support_ticket",
              attributes: {
                subject: ticket.subject,
                status: ticket.status,
                priority: ticket.try(:priority) || 1,
                workspace_id: ticket.workspace_id,
                workspace_name: ticket.workspace&.name,
                user_id: ticket.user_id,
                user_email: ticket.user&.email,
                user_display_name: ticket.user&.display_name,
                assigned_to_id: ticket.try(:assigned_to_id),
                message_count: ticket.support_ticket_messages.size,
                created_at: ticket.created_at,
                updated_at: ticket.updated_at
              }
            }
          end

          render json: { data: ticket_data, meta: pagination_meta(pagy) }
        end

        # GET /api/v1/admin/support_tickets/:id
        def show
          messages = @ticket.support_ticket_messages.includes(:user).recent.map do |msg|
            {
              id: msg.id,
              body: msg.body,
              user_id: msg.user_id,
              user_email: msg.user&.email,
              user_display_name: msg.user&.display_name,
              user_photo_url: msg.user&.photo_url,
              created_at: msg.created_at
            }
          end

          render json: {
            data: {
              id: @ticket.id,
              type: "support_ticket",
              attributes: {
                subject: @ticket.subject,
                status: @ticket.status,
                priority: @ticket.try(:priority) || 1,
                workspace_id: @ticket.workspace_id,
                workspace_name: @ticket.workspace&.name,
                workspace_slug: @ticket.workspace&.slug,
                user_id: @ticket.user_id,
                user_email: @ticket.user&.email,
                user_display_name: @ticket.user&.display_name,
                user_photo_url: @ticket.user&.photo_url,
                assigned_to_id: @ticket.try(:assigned_to_id),
                message_count: @ticket.support_ticket_messages.count,
                messages: messages,
                created_at: @ticket.created_at,
                updated_at: @ticket.updated_at
              }
            }
          }
        end

        # PATCH /api/v1/admin/support_tickets/:id
        def update
          allowed = {}
          allowed[:status] = params[:status] if params[:status].present?
          allowed[:priority] = params[:priority].to_i if params[:priority].present?
          allowed[:assigned_to_id] = params[:assigned_to_id] if params.key?(:assigned_to_id)

          if @ticket.update(allowed)
            AdminAuditLog.create!(
              admin: current_user,
              action: "update_support_ticket",
              resource_type: "SupportTicket",
              resource_id: @ticket.id,
              metadata: @ticket.previous_changes.except("updated_at")
            )

            render json: {
              message: "Ticket updated.",
              data: {
                id: @ticket.id,
                type: "support_ticket",
                attributes: {
                  subject: @ticket.subject,
                  status: @ticket.status,
                  priority: @ticket.try(:priority) || 1,
                  assigned_to_id: @ticket.try(:assigned_to_id),
                  updated_at: @ticket.updated_at
                }
              }
            }
          else
            render_error("Update failed.", status: :unprocessable_entity)
          end
        end

        # POST /api/v1/admin/support_tickets/:id/reply
        def reply
          message = @ticket.support_ticket_messages.build(
            user: current_user,
            body: params[:body]
          )

          if message.save
            @ticket.update(status: :in_progress) if @ticket.status_open?

            AdminAuditLog.create!(
              admin: current_user,
              action: "reply_support_ticket",
              resource_type: "SupportTicket",
              resource_id: @ticket.id,
              metadata: { message_id: message.id }
            )

            render json: {
              message: "Reply sent.",
              data: {
                id: message.id,
                body: message.body,
                user_id: message.user_id,
                user_email: current_user.email,
                user_display_name: current_user.display_name,
                created_at: message.created_at
              }
            }, status: :created
          else
            render_error("Reply failed: #{message.errors.full_messages.join(', ')}", status: :unprocessable_entity)
          end
        end

        private

        def set_ticket
          @ticket = SupportTicket.find(params[:id])
        end
      end
    end
  end
end

