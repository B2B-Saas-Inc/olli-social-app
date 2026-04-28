# frozen_string_literal: true

module Api
module V1
class ChecklistController < BaseController
# GET /api/v1/workspaces/:workspace_id/checklist
def index
items = current_workspace.checklist_items
.where(user: current_user)
.order(:created_at)

    render json: {  
      data: items.map do |item|  
        {  
          id: item.id,  
          type: "checklist_item",  
          attributes: {  
            item_key: item.item_key,  
            completed: item.completed?,  
            completed_at: item.completed_at  
          }  
        }  
      end  
    }  
  end

  # PATCH /api/v1/workspaces/:workspace_id/checklist/:id  
  def update  
    item = current_workspace.checklist_items  
                            .where(user: current_user)  
                            .find(params[:id])

    item.complete!

    render json: {  
      data: {  
        id: item.id,  
        type: "checklist_item",  
        attributes: {  
          item_key: item.item_key,  
          completed: item.completed?,  
          completed_at: item.completed_at  
        }  
      }  
    }  
  end  
end  
end
end

