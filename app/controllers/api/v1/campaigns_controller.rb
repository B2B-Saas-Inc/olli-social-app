# frozen_string_literal: true

module Api
  module V1
    class CampaignsController < BaseController
      before_action :set_campaign, only: %i[show update destroy]

      # Skip policy_scope — campaigns are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/campaigns
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        campaigns = current_workspace.campaigns
                                     .includes(:creator, :teams, :products, :assigned_users,
                                               :icps, :industries)

        if params[:my_campaigns].present?
          user_team_ids = current_user.team_ids
          direct_ids = Campaign.assigned_to(current_user).select(:id)
          team_campaign_ids = Campaign.for_team(user_team_ids).select(:id) if user_team_ids.any?
          campaigns = campaigns
                      .where(id: direct_ids)
                      .or(team_campaign_ids ? campaigns.where(id: team_campaign_ids) : campaigns.none)
                      .or(campaigns.where(created_by_id: current_user.id))
                      .distinct
                      .where(status: :active)
        else
          campaigns = campaigns.assigned_to(current_user) if params[:assigned_to_me].present?
          campaigns = campaigns.by_status(params[:status]) if params[:status].present?
          campaigns = campaigns.for_team(params[:team_id]) if params[:team_id].present?
        end

        # The app has always sent search; q is what the API documents.
        query = params[:q].presence || params[:search].presence
        campaigns = campaigns.where("title ILIKE ?", "%#{Campaign.sanitize_sql_like(query)}%") if query
        campaigns = campaigns.order(created_at: :desc)

        # The page's state sentence counts the whole list, not one page of it.
        render_paginated(campaigns, CampaignSerializer,
                         meta: { active_count: campaigns.unscope(:includes).status_active.count },
                         include: %i[creator assigned_users teams products icps industries])
      end

      # GET /api/v1/workspaces/:workspace_id/campaigns/:id
      def show
        authorize @campaign
        render_resource(@campaign, CampaignSerializer,
                        include: %i[creator assigned_users teams products icps industries])
      end

      # POST /api/v1/workspaces/:workspace_id/campaigns
      def create
        authorize Campaign.new(workspace: current_workspace), :create?
        result = CampaignService.new(current_user, current_workspace).create_campaign(campaign_params)

        if result[:success]
          PosthogService.capture(
            distinct_id: current_user.id,
            event: "campaign_created",
            properties: {
              workspace_id: current_workspace.id,
              campaign_id: result[:campaign].id,
              title: result[:campaign].title
            }
          )

          render_resource(result[:campaign], CampaignSerializer, status: :created,
                                                                 include: %i[creator assigned_users teams products icps industries])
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

          render_resource(result[:campaign], CampaignSerializer,
                          include: %i[creator assigned_users teams products icps industries])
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
          :campaign_length_type, :campaign_duration_days,
          :start_date, :end_date,
          platforms: [], tags: [],
          team_ids: [], product_ids: [],
          assigned_user_ids: [], icp_ids: [], industry_ids: [],
          messaging_snippets: [:text]
        )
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
