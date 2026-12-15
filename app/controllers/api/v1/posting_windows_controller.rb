# frozen_string_literal: true

# Posting windows (spec 8.3, 12.3). One set per workspace. Creates and edits
# return warnings for overlaps and out-of-hours set times; they never block a
# save except an end time that is not after the start.
module Api
  module V1
    class PostingWindowsController < BaseController
      require_module :posting_windows

      before_action :set_window, only: %i[show update destroy]

      PERMITTED = [:name, :start_minute, :end_minute, :timing_mode, :max_posts, :min_gap_minutes, :team_id, :position,
                   { days: [], fixed_times: [], platforms: [] }].freeze

      # GET /v1/workspaces/:workspace_id/posting_windows
      def index
        authorize PostingWindow.new(workspace: current_workspace)
        windows = policy_scope(current_workspace.posting_windows).includes(:team).ordered
        render json: PostingWindowSerializer.new(windows.to_a, params: { user: current_user }).serializable_hash.merge(
          meta: { settings: ::Posting::Settings.new(current_workspace).to_h, time_zone: current_workspace.tz.tzinfo.name }
        )
      end

      # GET /v1/workspaces/:workspace_id/posting_windows/:id
      def show
        authorize @window
        render_resource(@window, PostingWindowSerializer)
      end

      # POST /v1/workspaces/:workspace_id/posting_windows
      def create
        window = current_workspace.posting_windows.build(window_params)
        window.position = current_workspace.posting_windows.maximum(:position).to_i + 1 unless window_params.key?(:position)
        authorize window
        save(window, :created)
      end

      # PATCH /v1/workspaces/:workspace_id/posting_windows/:id
      def update
        authorize @window
        @window.assign_attributes(window_params)
        save(@window, :ok)
      end

      # DELETE /v1/workspaces/:workspace_id/posting_windows/:id
      def destroy
        authorize @window
        @window.destroy!
        head :no_content
      end

      private

      def set_window
        @window = current_workspace.posting_windows.find(params[:id])
      end

      def window_params
        source = params[:posting_window].presence || params
        source.permit(*PERMITTED)
      end

      def save(window, status)
        if window.save
          ::Posting::Telemetry.window_saved(window, user: current_user)
          render_resource(window, PostingWindowSerializer, status: status, meta: { warnings: window.warnings })
        else
          render_error(window.errors.full_messages.first, code: "invalid_posting_window", details: window.errors.full_messages)
        end
      end
    end
  end
end
