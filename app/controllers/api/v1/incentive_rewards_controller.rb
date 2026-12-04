# frozen_string_literal: true

module Api
  module V1
    class IncentiveRewardsController < BaseController
      require_module :incentives

      before_action :set_reward, only: %i[show update destroy]

      # Skip policy_scope — rewards are scoped by workspace, not policy_scope
      skip_after_action :verify_policy_scoped, only: :index

      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        rewards = current_workspace.incentive_rewards.active_rewards.order(point_cost: :asc)
        user_balance = UserPointBalance.find_or_initialize_by(
          user: current_user, workspace: current_workspace
        )

        render json: {
          data: rewards.map { |r| serialize_reward(r) },
          meta: {
            user_points: user_balance.available_points,
            total_earned: user_balance.total_earned,
            total_redeemed: user_balance.total_redeemed
          }
        }
      end

      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        render json: { data: serialize_reward(@reward) }
      end

      def create
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        authorize_admin!

        reward = current_workspace.incentive_rewards.build(reward_params)

        if reward.save
          render json: { data: serialize_reward(reward) }, status: :created
        else
          render json: { errors: reward.errors.full_messages }, status: :unprocessable_content
        end
      end

      def update
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        authorize_admin!

        if @reward.update(reward_params)
          render json: { data: serialize_reward(@reward) }
        else
          render json: { errors: @reward.errors.full_messages }, status: :unprocessable_content
        end
      end

      def destroy
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        authorize_admin!

        @reward.update!(active: false)
        render json: { data: nil }
      end

      private

      def set_reward
        @reward = current_workspace.incentive_rewards.find(params[:id])
      end

      def reward_params
        params.require(:incentive_reward).permit(
          :name, :description, :reward_type, :point_cost,
          :quantity_available, :active, metadata: {}
        )
      end

      def authorize_admin!
        policy = WorkspacePolicy.new(current_user, current_workspace)
        render json: { error: "Forbidden" }, status: :forbidden unless policy.manage?
      end

      def serialize_reward(reward)
        {
          id: reward.id,
          name: reward.name,
          description: reward.description,
          reward_type: reward.reward_type,
          point_cost: reward.point_cost,
          quantity_available: reward.quantity_available,
          quantity_redeemed: reward.quantity_redeemed,
          remaining: reward.remaining == Float::INFINITY ? nil : reward.remaining,
          available: reward.available?,
          active: reward.active
        }
      end
    end
  end
end
