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
end  
end
end

