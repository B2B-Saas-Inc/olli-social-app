# frozen_string_literal: true

module Api
  module V1
    class PointRedemptionsController < BaseController
      before_action :set_redemption, only: [:show, :approve, :reject, :fulfill]

      def index
        scope = if admin?
          current_workspace.point_redemptions.includes(:user, :incentive_reward)
        else
          current_workspace.point_redemptions.where(user: current_user).includes(:incentive_reward)
        end

        redemptions = scope.recent.limit(50)
        render json: { data: redemptions.map { |r| serialize_redemption(r) } }
      end

      def create
        reward = current_workspace.incentive_rewards.available.find(params[:incentive_reward_id])
        balance = UserPointBalance.find_or_initialize_by(user: current_user, workspace: current_workspace)

        unless balance.can_afford?(reward.point_cost)
          return render json: { error: "Insufficient points" }, status: :unprocessable_entity
        end

        redemption = current_workspace.point_redemptions.create!(
          user: current_user,
          incentive_reward: reward,
          points_spent: reward.point_cost,
          status: :pending
        )

        render json: { data: serialize_redemption(redemption) }, status: :created
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Reward not available" }, status: :not_found
      end

      def approve
        authorize_admin!
        @redemption.approve!(current_user, notes: params[:notes])
        render json: { data: serialize_redemption(@redemption) }
      end

      def reject
        authorize_admin!
        @redemption.reject!(current_user, notes: params[:notes])
        render json: { data: serialize_redemption(@redemption) }
      end

      def fulfill
        authorize_admin!
        @redemption.fulfill!(notes: params[:notes])
        render json: { data: serialize_redemption(@redemption) }
      end

      private

      def set_redemption
        @redemption = current_workspace.point_redemptions.find(params[:id])
      end

      def admin?
        WorkspacePolicy.new(current_user, current_workspace).manage?
      end

      def authorize_admin!
        render json: { error: "Forbidden" }, status: :forbidden unless admin?
      end

      def serialize_redemption(redemption)
        {
          id: redemption.id,
          status: redemption.status,
          points_spent: redemption.points_spent,
          reward: { id: redemption.incentive_reward.id, name: redemption.incentive_reward.name },
          user: { id: redemption.user.id, name: redemption.user.display_name },
          created_at: redemption.created_at,
          approved_at: redemption.approved_at,
          fulfilled_at: redemption.fulfilled_at,
          admin_notes: redemption.admin_notes
        }
      end
    end
  end
end
