# frozen_string_literal: true

# The rules across all posting windows (spec 8.3, 11.7, 12.3): the minimum gap,
# what it is counted on, and what happens outside a window.
module Api
  module V1
    class PostingSettingsController < BaseController
      require_module :posting_windows

      skip_after_action :verify_policy_scoped

      # GET /v1/workspaces/:workspace_id/posting_settings
      def show
        authorize PostingWindow.new(workspace: current_workspace), :index?
        render_settings(::Posting::Settings.new(current_workspace).to_h)
      end

      # PATCH /v1/workspaces/:workspace_id/posting_settings
      # Body: { posting_settings: { min_gap_minutes, min_gap_scope, outside_window_policy } }
      def update
        authorize PostingWindow.new(workspace: current_workspace), :update_settings?
        source = params[:posting_settings].presence || params
        render_settings(::Posting::Settings.new(current_workspace).update!(source.permit(*::Posting::Settings::KEYS).to_h))
      rescue ::Posting::Settings::Invalid => e
        render_error(e.message, code: "invalid_posting_settings")
      end

      private

      def render_settings(settings)
        render json: { data: { id: current_workspace.id, type: "posting_settings", attributes: settings } }
      end
    end
  end
end
