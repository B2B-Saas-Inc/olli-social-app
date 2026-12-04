# frozen_string_literal: true

# Controller: BillingController
# Manages billing, subscriptions, trials, and invoices for the workspace.
# Authorized via workspace membership (show) and admin role (mutations).
module Api
  module V1
    class BillingController < BaseController
      skip_before_action :enforce_active_subscription

      before_action :require_workspace_admin!, except: [:show]

      # Skip policy_scope - billing is not a standard index/resource pattern
      skip_after_action :verify_policy_scoped

      # GET /api/v1/workspaces/:workspace_id/billing
      # Returns billing state, plan, subscription, usage, and available plans.
      # Returns the current billing state: plan, subscription, usage, and available plans.
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        subscription = current_workspace.workspace_subscription
        plan = subscription&.subscription_plan

        render json: {
          data: {
            current_plan: plan ? plan_data(plan) : nil,
            subscription_status: subscription&.status,
            stripe_customer_id: subscription&.stripe_customer_id,
            current_period_start: subscription&.current_period_start,
            current_period_end: subscription&.current_period_end,
            cancel_at_period_end: subscription&.cancel_at_period_end || false,
            trial_ends_at: subscription&.trial_ends_at,
            usage: usage_data,
            plans: SubscriptionPlan.active.order(:price_per_user_cents).map { |p| plan_data(p) },
            team_usage: team_usage_data
          }
        }, status: :ok
      end

      # POST /api/v1/workspaces/:workspace_id/billing/checkout
      # Creates a Stripe Checkout Session for a new subscription.
      def checkout
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        plan = plan_on_sale
        return render_invalid_plan unless plan

        service = ::StripeIntegration::BillingService.new(current_workspace)
        session = service.create_checkout_session(
          price_id: plan.stripe_price_id,
          success_url: "#{frontend_url}/billing?status=success",
          cancel_url: "#{frontend_url}/billing"
        )

        PosthogService.capture(
          distinct_id: current_user.id,
          event: "checkout_started",
          properties: { workspace_id: current_workspace.id, price_id: plan.stripe_price_id }
        )

        render json: { data: { checkout_url: session.url } }
      rescue ::StripeIntegration::BillingService::BillingError => e
        render json: { error: { code: "billing_error", message: e.message } }, status: :unprocessable_content
      end

      # POST /api/v1/workspaces/:workspace_id/billing/portal
      # Creates a Stripe Customer Portal session.
      # Creates a Stripe Customer Portal session for self-service billing management.
      def portal
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        service = ::StripeIntegration::BillingService.new(current_workspace)
        session = service.create_portal_session(
          return_url: "#{frontend_url}/billing"
        )

        render json: { data: { portal_url: session.url } }
      rescue ::StripeIntegration::BillingService::BillingError => e
        render json: { error: { code: "billing_error", message: e.message } }, status: :unprocessable_content
      end

      # POST /api/v1/workspaces/:workspace_id/billing/trial
      # Starts the workspace's one trial of a paid plan. The server sets its length.
      def trial
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        plan = plan_on_sale
        return render_invalid_plan unless plan

        service = ::StripeIntegration::BillingService.new(current_workspace)
        subscription = service.start_trial(plan: plan)

        PosthogService.capture(
          distinct_id: current_user.id,
          event: "trial_started",
          properties: { workspace_id: current_workspace.id, plan_id: plan.id, plan_name: plan.name }
        )

        render json: {
          data: { message: "Trial started successfully.", trial_ends_at: subscription.trial_ends_at }
        }, status: :created
      rescue ::StripeIntegration::BillingService::BillingError => e
        render json: { error: { code: "billing_error", message: e.message } }, status: :unprocessable_content
      end

      # GET /api/v1/workspaces/:workspace_id/billing/invoices
      # Returns paginated invoices.
      # Returns paginated invoice history for the workspace.
      def invoices
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        invoice_records = current_workspace.invoices.order(created_at: :desc)
        render_paginated(invoice_records, InvoiceSerializer)
      end

      private

      # The plan named by `price_id`, if it is a paid one we sell: Stripe would
      # subscribe to any price in the account. Requiring the parameter keeps a
      # missing one from matching a plan that has no price.
      def plan_on_sale
        SubscriptionPlan.active.paid.find_by(stripe_price_id: params.require(:price_id))
      end

      def render_invalid_plan
        render_error("Invalid or unavailable plan", status: :unprocessable_content, code: "INVALID_PLAN")
      end

      def plan_data(plan)
        {
          id: plan.id, name: plan.name, slug: plan.slug,
          price_per_user_cents: plan.price_per_user_cents,
          price_per_user_dollars: plan.price_per_user_dollars,
          features: plan.features, limits: plan.limits,
          active: plan.active, free: plan.free?,
          stripe_price_id: plan.stripe_price_id
        }
      end

      def usage_data
        limits = current_limits
        return {} unless limits

        ai_logs = current_workspace.ai_usage_logs.this_month
        {
          members_used: current_workspace.active_member_count,
          members_limit: limits["members"],
          integrations_used: current_workspace.integrations.active_integrations.count,
          integrations_limit: limits["integrations"],
          drafts_used: current_workspace.feature_usages.find_by(feature: "drafts")&.current_count || 0,
          drafts_limit: limits["drafts"],
          ai_requests_used: ai_logs.count,
          ai_requests_limit: limits["ai_generations"],
          total_tokens: ai_logs.sum(:input_tokens) + ai_logs.sum(:output_tokens)
        }
      end

      # The limits of the plan the workspace is on now. The usage quota holds a
      # copy made when the workspace was created, which a change of plan does not
      # rewrite, so it is read only where there is no subscription.
      def current_limits
        subscription = current_workspace.workspace_subscription
        return current_workspace.usage_quota&.limits unless subscription

        limits = subscription.subscription_plan.limits
        seats = subscription.manual_seat_cap
        seats ? limits.merge("members" => seats) : limits
      end

      def team_usage_data
        memberships = current_workspace.workspace_memberships.active_members.includes(:user)
        memberships.map do |membership|
          user_logs = current_workspace.ai_usage_logs.this_month.where(user: membership.user)
          {
            user_id: membership.user.id, display_name: membership.user.display_name,
            email: membership.user.email, role: membership.role,
            request_count: user_logs.count,
            total_tokens: user_logs.sum(:input_tokens) + user_logs.sum(:output_tokens)
          }
        end
      end

      def frontend_url
        ENV.fetch("FRONTEND_URL", "http://localhost:5173")
      end
    end
  end
end
