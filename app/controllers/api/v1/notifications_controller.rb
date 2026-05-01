module Api
  module V1
    class NotificationsController < BaseController
      before_action :set_notification, only: %i[update destroy]

      # Skip policy_scope — notifications are scoped by workspace + user, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/notifications
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        notifications = current_workspace.notifications
                                         .where(user: current_user)

        notifications = notifications.unread if params[:unread] == "true"
        notifications = notifications.by_type(params[:type]) if params[:type].present?

        notifications = notifications.order(created_at: :desc)

        render_paginated(notifications, NotificationSerializer)
      end

      # PATCH /api/v1/workspaces/:workspace_id/notifications/:id
      def update
        authorize @notification
        @notification.mark_read!
        render_resource(@notification, NotificationSerializer)
      end

      # DELETE /api/v1/workspaces/:workspace_id/notifications/:id
      def destroy
        authorize @notification
        @notification.destroy!
        render json: { message: "Notification deleted." }, status: :ok
      end

      # POST /api/v1/workspaces/:workspace_id/notifications/mark_all_read
      def mark_all_read
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        count = Notification.mark_all_read!(
          user_id: current_user.id,
          workspace_id: current_workspace.id
        )
        render json: { message: "All notifications marked as read.", count: count }, status: :ok
      end

      private

      def set_notification
        @notification = current_workspace.notifications
                                         .where(user: current_user)
                                         .find(params[:id])
      end
    end
  end
end
