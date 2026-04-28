# frozen_string_literal: true

# Controller: NotificationPreferencesController
# Manages notification preferences for the current user in a workspace.
# Authorized via workspace membership.
module Api
  module V1
    class NotificationPreferencesController < BaseController
      # Skip policy_scope - singleton resource
      skip_after_action :verify_policy_scoped

      # GET /api/v1/workspaces/:workspace_id/notification_preferences
      # Returns the current user's notification preferences.
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        pref = NotificationPreference.for(current_user, current_workspace)

        render json: {
          data: {
            id: pref.id,
            type: "notification_preference",
            attributes: {
              preferences: pref.preferences,
              defaults: NotificationPreference::DEFAULT_PREFERENCES,
              valid_categories: NotificationPreference::VALID_CATEGORIES,
              valid_channels: NotificationPreference::VALID_CHANNELS,
              updated_at: pref.updated_at
            }
          }
        }
      end

      # PATCH /api/v1/workspaces/:workspace_id/notification_preferences
      # Updates the current user's notification preferences.
      def update
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        pref = NotificationPreference.for(current_user, current_workspace)
        pref.update!(preferences: params.require(:preferences).to_unsafe_h)

        render json: {
          data: {
            id: pref.id,
            type: "notification_preference",
            attributes: {
              preferences: pref.preferences,
              updated_at: pref.updated_at
            }
          }
        }
      end
    end
  end
end
