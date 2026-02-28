# frozen_string_literal: true

# NOTE: This file includes PostHog tracking additions on top of the
# notification wiring from Bundle 2. The full controller is provided.

module Api
  module V1
    class CampaignsController < BaseController
      before_action :set_campaign, only: [:show, :update, :destroy]

      # GET /api/v1/workspaces/:workspace_id/campaigns
      def index
        campaigns = current_workspace.campaigns.includes(:creator, :team, :assigned_users)

        if params[:my_campaigns].present?
          user_team_ids = current_user.team_ids
          direct_ids = Campaign.assigned_to(current_user).select(:id)
          campaigns = campaigns
            .where(id: direct_ids)
            .or(campaigns.where(team_id: user_team_ids))
            .distinct
            .where(status: :active)
        else
          campaigns = campaigns.assigned_to(current_user) if params[:assigned_to_me].present?
          campaigns = campaigns.by_status(params[:status]) if params[:status].present?
          campaigns = campaigns.for_team(params[:team_id]) if params[:team_id].present?
        end

        campaigns = campaigns.where("title ILIKE ?", "%#{Campaign.sanitize_sql_like(params[:q])}%") if params[:q].present?

        render_paginated(campaigns, CampaignSerializer, include: [:creator, :assigned_users, :team])
      end

      # GET /api/v1/workspaces/:workspace_id/campaigns/:id
      def show
        authorize @campaign
        render_resource(@campaign, CampaignSerializer, include: [:creator, :assigned_users, :team])
      end

      # POST /api/v1/workspaces/:workspace_id/campaigns
      def create
        result = CampaignService.new(current_user, current_workspace).create_campaign(campaign_params)

        if result[:success]
          # PostHog tracking
          PosthogService.capture(
            distinct_id: current_user.id,
            event: "campaign_created",
            properties: {
              workspace_id: current_workspace.id,
              campaign_id: result[:campaign].id,
              title: result[:campaign].title
            }
          )

          # Notify assigned users about their new campaign assignment
          notify_assigned_users(result[:campaign])

          render_resource(result[:campaign], CampaignSerializer, status: :created)
        else
          render_error(result[:error], details: result[:details])
        end
      end

      # PATCH /api/v1/workspaces/:workspace_id/campaigns/:id
      def update
        authorize @campaign

        previous_assigned_ids = @campaign.assigned_user_ids || []

        result = CampaignService.new(current_user, current_workspace).update_campaign(
          campaign: @campaign,
          params: campaign_params
        )

        if result[:success]
          new_assigned_ids = (result[:campaign].assigned_user_ids || []) - previous_assigned_ids
          if new_assigned_ids.any?
            new_users = User.where(id: new_assigned_ids)
            notify_campaign_users(result[:campaign], new_users)
          end

          render_resource(result[:campaign], CampaignSerializer)
        else
          render_error(result[:error], details: result[:details])
        end
      end

      # DELETE /api/v1/workspaces/:workspace_id/campaigns/:id
      def destroy
        authorize @campaign
        @campaign.destroy!
        render json: { message: "Campaign deleted successfully." }, status: :ok
      end

      private

      def set_campaign
        @campaign = current_workspace.campaigns.find(params[:id])
      end

      def campaign_params
        params.require(:campaign).permit(
          :title, :description, :purpose, :status,
          :team_id, :start_date, :end_date,
          assigned_user_ids: [], icp_ids: [], industry_ids: []
        )
      end

      def notify_assigned_users(campaign)
        return unless campaign.respond_to?(:assigned_users)

        campaign.assigned_users.each do |assigned_user|
          next if assigned_user.id == current_user.id

          NotificationService.new(workspace: current_workspace).campaign_assigned(
            campaign: campaign,
            user: assigned_user,
            assigned_by: current_user
          )
        end
      rescue StandardError => e
        Rails.logger.error("[CampaignsController] Failed to notify assigned users: #{e.message}")
      end

      def notify_campaign_users(campaign, users)
        notification_service = NotificationService.new(workspace: current_workspace)
        users.each do |user|
          next if user.id == current_user.id

          notification_service.campaign_assigned(
            campaign: campaign,
            user: user,
            assigned_by: current_user
          )
        end
      rescue StandardError => e
        Rails.logger.error("[CampaignsController] Failed to notify newly assigned users: #{e.message}")
      end
    end
  end
end
