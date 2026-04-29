# frozen_string_literal: true

module Api
  module V1
    class RssFeedsController < BaseController
      before_action :set_rss_feed, only: [:show, :update, :destroy, :sync]

      # Skip policy_scope verification -- this controller uses authorize()
      # with a new record rather than policy_scope() for index authorization.
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/rss_feeds
      def index
        authorize RssFeed.new(workspace: current_workspace)
        feeds = current_workspace.rss_feeds.order(created_at: :desc)
        render_paginated(feeds, RssFeedSerializer)
      end

      # GET /api/v1/workspaces/:workspace_id/rss_feeds/:id
      def show
        authorize @rss_feed
        render_resource(@rss_feed, RssFeedSerializer)
      end

      # POST /api/v1/workspaces/:workspace_id/rss_feeds
      def create
        authorize RssFeed.new(workspace: current_workspace)

        url = params.dig(:rss_feed, :url).to_s
        begin
          ssrf_checker.validate_url!(url)
        rescue SsrfGuard::UnsafeUrlError => e
          return render_error(e.message, status: :unprocessable_entity)
        end

        feed = current_workspace.rss_feeds.build(rss_feed_params)
        feed.creator = current_user

        if feed.save
          feed.update!(sync_status: :pending)
          RssFeedSyncJob.perform_later(current_workspace.id, rss_feed_id: feed.id)
          render_resource(feed, RssFeedSerializer, status: :created)
        else
          render_error(feed.errors.full_messages.first, status: :unprocessable_entity)
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/rss_feeds/:id
      def update
        authorize @rss_feed

        if @rss_feed.update(rss_feed_params)
          render_resource(@rss_feed, RssFeedSerializer)
        else
          render_error(@rss_feed.errors.full_messages.first, status: :unprocessable_entity)
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/rss_feeds/:id
      def destroy
        authorize @rss_feed
        @rss_feed.destroy!
        render json: { message: "Feed deleted successfully." }, status: :ok
      end

      # POST /api/v1/workspaces/:workspace_id/rss_feeds/:id/sync
      def sync
        authorize @rss_feed
        @rss_feed.update!(sync_status: :pending)
        RssFeedSyncJob.perform_later(current_workspace.id, rss_feed_id: @rss_feed.id)
        render json: { message: "Sync enqueued." }, status: :accepted
      end

      private

      def set_rss_feed
        @rss_feed = current_workspace.rss_feeds.find(params[:id])
      end

      def ssrf_checker
        @ssrf_checker ||= Object.new.tap { |o| o.extend(SsrfGuard) }
      end

      def rss_feed_params
        params.require(:rss_feed).permit(:url, :name)
      end
    end
  end
end
