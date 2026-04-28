# frozen_string_literal: true

module Api
  module V1
    module Admin
      class SubscriptionPlansController < BaseController
        before_action :require_superadmin!
        before_action :set_plan, only: [:show, :update, :archive]
        skip_before_action :set_current_workspace

        # GET /api/v1/admin/subscription_plans
        def index
          plans = SubscriptionPlan.order(:price_per_user_cents)
          render json: {
            data: plans.map do |plan|
              SubscriptionPlanSerializer.new(plan).serializable_hash[:data]
            end
          }
        end

        # GET /api/v1/admin/subscription_plans/:id
        def show
          render_resource(@plan, SubscriptionPlanSerializer)
        end

        # POST /api/v1/admin/subscription_plans
        def create
          plan = SubscriptionPlan.new(plan_params)
          if plan.save
            render_resource(plan, SubscriptionPlanSerializer, status: :created)
          else
            render json: {
              error: {
                code: "unprocessable_entity",
                message: "Plan creation failed.",
                details: plan.errors.full_messages
              }
            }, status: :unprocessable_entity
          end
        end

        # PATCH /api/v1/admin/subscription_plans/:id
        def update
          if @plan.update(plan_params)
            render_resource(@plan, SubscriptionPlanSerializer)
          else
            render json: {
              error: {
                code: "unprocessable_entity",
                message: "Update failed.",
                details: @plan.errors.full_messages
              }
            }, status: :unprocessable_entity
          end
        end

        # POST /api/v1/admin/subscription_plans/:id/archive
        def archive
          @plan.update!(archived_at: Time.current, active: false)

          AdminAuditLog.create!(
            admin: current_user,
            action: "archive_plan",
            resource_type: "SubscriptionPlan",
            resource_id: @plan.id,
            metadata: { plan_name: @plan.name, plan_slug: @plan.slug }
          )

          render json: {
            message: "Plan archived.",
            data: SubscriptionPlanSerializer.new(@plan).serializable_hash[:data]
          }
        end

        private

        def set_plan
          @plan = SubscriptionPlan.find(params[:id])
        end

        def plan_params
          params.require(:subscription_plan).permit(
            :name, :slug, :stripe_price_id, :stripe_product_id,
            :price_per_user_cents, :active,
            features: [], limits: {}
          )
        end
      end
    end
  end
end
