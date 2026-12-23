# frozen_string_literal: true

# The caller's interface preferences in one workspace (spec 4.2, 4.3, 11.9):
# whether the sidebar is collapsed, which pages' side columns are hidden, how
# the calendar's week view is trimmed, and whether the post editor underlines
# clichés (on until turned off).
# Kept on the membership, so they follow the person across devices.
module Api
  module V1
    class PreferencesController < BaseController
      skip_after_action :verify_policy_scoped

      # GET /v1/workspaces/:workspace_id/me/preferences
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        render_preferences(membership.ui_preferences || {})
      end

      # PATCH /v1/workspaces/:workspace_id/me/preferences
      # Body: { preferences: { sidebar_collapsed: true, side_column_hidden: { feed: true },
      #   calendar_week: { weekdays_only: true, start_hour: 8, end_hour: 18 } } }
      def update
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        render_preferences(membership.merge_ui_preferences!(preference_params))
      rescue WorkspaceMembership::InvalidPreference => e
        render_error(e.message, code: "invalid_preference")
      end

      private

      def membership
        @membership ||= current_workspace.workspace_memberships.find_by!(user_id: current_user.id)
      end

      def preference_params
        source = params[:preferences].presence || params
        source.permit(:sidebar_collapsed, :underline_cliches, side_column_hidden: WorkspaceMembership::SIDE_COLUMN_PAGES,
                                                              calendar_week: %i[weekdays_only start_hour end_hour]).to_h
      end

      def render_preferences(prefs)
        render json: {
          data: {
            id: membership.id,
            type: "ui_preferences",
            attributes: {
              sidebar_collapsed: prefs["sidebar_collapsed"] == true,
              side_column_hidden: prefs["side_column_hidden"] || {},
              calendar_week: WorkspaceMembership.calendar_week_from(prefs),
              underline_cliches: prefs["underline_cliches"] != false
            }
          }
        }
      end
    end
  end
end
