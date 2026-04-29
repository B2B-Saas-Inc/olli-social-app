# frozen_string_literal: true

module Api
  module V1
    class CampaignRssFeedsController < BaseController
      before_action :set_campaign

      # Skip policy_scope verification -- this controller uses authorize()
      # with a new record rather than policy_scope() for index authorization.
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/campaigns/:campaign_id/rss_feeds
      def index
        authorize CampaignRssFeed.new(campaign: @campaign), :index?
        feeds = @campaign.rss_feeds.order(created_at: :desc)
        render_paginated(feeds, RssFeedSerializer)
      end

      # POST /api/v1/workspaces/:workspace_id/campaigns/:campaign_id/rss_feeds
      def create
        authorize CampaignRssFeed.new(campaign: @campaign), :create?

        rss_feed = current_workspace.rss_feeds.find_by(id: params[:rss_feed_id])
        return render_error("Feed not found in this workspace.", status: :not_found) unless rss_feed

        assoc = CampaignRssFeed.new(campaign: @campaign, rss_feed: rss_feed)
        if assoc.save
          render json: { message: "Feed associated with campaign." }, status: :created
        else
          render_error(assoc.errors.full_messages.first, status: :unprocessable_entity)
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/campaigns/:campaign_id/rss_feeds/:id
      def destroy
        authorize CampaignRssFeed.new(campaign: @campaign), :destroy?

        assoc = @campaign.campaign_rss_feeds.find(params[:id])
        assoc.destroy!
        render json: { message: "Feed removed from campaign." }, status: :ok
      end

      private

      def set_campaign
        @campaign = current_workspace.campaigns.find(params[:campaign_id])
      end
    end
  end
end
