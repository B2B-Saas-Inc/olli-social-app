# frozen_string_literal: true

module Api
  module V1
    class PointRedemptionsController < BaseController
      require_module :incentives

      before_action :set_redemption, only: %i[show approve reject fulfill]

      # Skip policy_scope — redemptions are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        scope = if admin?
                  current_workspace.point_redemptions.includes(:user, :incentive_reward)
                else
                  current_workspace.point_redemptions.where(user: current_user).includes(:incentive_reward)
                end

        redemptions = scope.recent.limit(50)
        render json: { data: redemptions.map { |r| serialize_redemption(r) } }
      end

      def create
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        reward = current_workspace.incentive_rewards.available.find(params[:incentive_reward_id])
        balance = UserPointBalance.find_or_initialize_by(user: current_user, workspace: current_workspace)

        return render json: { error: "Insufficient points" }, status: :unprocessable_content unless balance.can_afford?(reward.point_cost)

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
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        authorize_admin!

        @redemption.approve!(current_user, notes: params[:notes])
        render json: { data: serialize_redemption(@redemption) }
      end

      def reject
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        authorize_admin!

        @redemption.reject!(current_user, notes: params[:notes])
        render json: { data: serialize_redemption(@redemption) }
      end

      def fulfill
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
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
          user: redemption.user && { id: redemption.user.id, name: redemption.user.display_name },
          created_at: redemption.created_at,
          approved_at: redemption.approved_at,
          fulfilled_at: redemption.fulfilled_at,
          admin_notes: redemption.admin_notes
        }
      end
    end
  end
end
