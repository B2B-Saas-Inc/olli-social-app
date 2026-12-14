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

      # PATCH/PUT /api/v1/workspaces/:workspace_id/notification_preferences
      # Body: { preferences: { <category>: { <channel>: true|false } } }.
      # A partial body changes only what it names.
      def update
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        pref = NotificationPreference.for(current_user, current_workspace)

        return render_error(pref.errors.full_messages.to_sentence, status: :unprocessable_entity) unless pref.update_preferences(preferences_param)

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

      private

      # Web builds before this fix sent the map under notification_preferences;
      # accept it until every open tab has reloaded.
      def preferences_param
        key = params.key?(:preferences) ? :preferences : :notification_preferences
        params.require(key)
      end
    end
  end
end
