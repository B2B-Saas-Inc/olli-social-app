# frozen_string_literal: true

# The Feed's three approval settings (spec 6.1, 12.1). Anyone reads them;
# admins change them.
module Api
  module V1
    class FeedSettingsController < BaseController
      require_module :feed

      skip_after_action :verify_policy_scoped

      # GET /v1/workspaces/:workspace_id/feed_settings
      def show
        authorize FeedItem.new(workspace: current_workspace), :settings?
        render_settings(::Feed::Settings.new(current_workspace).to_h)
      end

      # PATCH /v1/workspaces/:workspace_id/feed_settings
      # Body: { feed_settings: { approve_company_posts, hold_member_posts, hold_rss_items } }
      def update
        authorize FeedItem.new(workspace: current_workspace), :update_settings?
        source = params[:feed_settings].presence || params
        render_settings(::Feed::Settings.new(current_workspace).update!(source.permit(*::Feed::Settings::KEYS.keys).to_h))
      end

      private

      def render_settings(settings)
        render json: { data: { id: current_workspace.id, type: "feed_settings", attributes: settings } }
      end
    end
  end
end
