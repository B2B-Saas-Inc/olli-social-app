# frozen_string_literal: true

# Controller: ChecklistController
# Manages onboarding checklist items for the current user in a workspace.
# Authorized via workspace membership.
module Api
  module V1
    class ChecklistController < BaseController
      # Skip policy_scope since index returns user-specific checklist items
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/checklist
      # Returns the current user's checklist items.
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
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
      # Marks a checklist item as complete.
      def update
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        item = current_workspace.checklist_items.find_by!(id: params[:id], user: current_user)
        item.complete! unless item.completed?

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
