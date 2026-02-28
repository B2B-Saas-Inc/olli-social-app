# frozen_string_literal: true

module Api
  module V1
    class NotificationPreferencesController < BaseController
      # GET /api/v1/workspaces/:workspace_id/notification_preferences
      def show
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
      def update
        pref = NotificationPreference.for(current_user, current_workspace)

        if pref.update_preferences(preference_params)
          render json: {
            data: {
              id: pref.id,
              type: "notification_preference",
              attributes: {
                preferences: pref.preferences,
                updated_at: pref.updated_at
              }
            },
            message: "Notification preferences updated successfully."
          }
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Failed to update notification preferences.",
              details: pref.errors.full_messages
            }
          }, status: :unprocessable_entity
        end
      end

      private

      def preference_params
        # Accept nested hash of { category => { channel => boolean } }
        params.require(:notification_preference).permit!.to_h
      end
    end
  end
end
