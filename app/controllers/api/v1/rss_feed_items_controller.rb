# frozen_string_literal: true

module Api
  module V1
    class RssFeedItemsController < BaseController
      # Index uses `authorize` with a new record instead of `policy_scope`;
      # skip Pundit's scope verification to prevent PolicyScopingNotPerformedError.
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/rss_feed_items
      def index
        authorize RssFeedItem.new(workspace: current_workspace)

        items = current_workspace.rss_feed_items
                                 .includes(rss_feed: :campaign_rss_feeds)
                                 .order(published_at: :desc)

        render_paginated(items, RssFeedItemSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/rss_feed_items/:id
      def show
        item = current_workspace.rss_feed_items
                                .includes(rss_feed: :campaign_rss_feeds)
                                .find(params[:id])
        authorize item
        render_resource(item, RssFeedItemSerializer)
      end
    end
  end
end
