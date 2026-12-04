# frozen_string_literal: true

module Api
  module V1
    # Publishes or schedules one piece of content to several accounts at once.
    class SocialPostsController < BaseController
      # POST /api/v1/workspaces/:workspace_id/social_posts
      def create
        authorize CalendarEvent.new(workspace: current_workspace), :create?, policy_class: CalendarEventPolicy

        events = ::Social::Composer.new(workspace: current_workspace, user: current_user).call(
          account_ids: params[:social_account_ids],
          content: params[:content],
          scheduled_for: params[:scheduled_for].presence,
          media_asset: params[:media_asset_id].presence && current_workspace.assets.find(params[:media_asset_id]),
          campaign: params[:campaign_id].presence && current_workspace.campaigns.find(params[:campaign_id])
        )
        track(events)

        render json: { data: CalendarEventSerializer.new(events).serializable_hash[:data] }, status: :created
      rescue ::Social::Composer::Invalid => e
        render_error(e.message, code: "invalid_post", details: e.details)
      end

      private

      def track(events)
        events.each do |event|
          PosthogService.capture(
            distinct_id: current_user.id,
            event: "content_scheduled",
            properties: { workspace_id: current_workspace.id, platform: event.platform,
                          scheduled_for: event.scheduled_for&.iso8601, is_recurring: false }
          )
        end
      end
    end
  end
end
