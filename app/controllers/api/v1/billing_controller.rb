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
      # Creates a Stripe Checkout session for the given plan.
      def checkout
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
        # Validate price_id against known active plans before sending to Stripe
        plan = SubscriptionPlan.active.find_by(stripe_price_id: params[:price_id])
        return render json: { error: "Invalid or unavailable plan" }, status: :unprocessable_entity unless plan
        return render_error('Invalid or unavailable plan', status: :unprocessable_entity, code: 'INVALID_PLAN') unless plan

        PosthogService.capture(
          distinct_id: current_user.id,
          event: "checkout_started",
          properties: { workspace_id: current_workspace.id, price_id: plan.stripe_price_id }
        )

        service = ::StripeIntegration::BillingService.new(current_workspace)
        session = service.create_checkout_session(
          price_id: plan.stripe_price_id,
          success_url: "#{frontend_url}/billing?status=success",
          cancel_url: "#{frontend_url}/billing"
        )

        render json: { data: { checkout_url: session.url } }
      rescue ::StripeIntegration::BillingService::BillingError => e
        render json: { error: { code: "billing_error", message: e.message } }, status: :unprocessable_entity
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
        render json: { error: { code: "billing_error", message: e.message } }, status: :unprocessable_entity
      end

      # POST /api/v1/workspaces/:workspace_id/billing/trial
      # Starts a trial subscription. Validates price_id against known plans.
      def trial
        authorize current_workspace, :update?, policy_class: WorkspaceMemberPolicy
      # Starts a trial subscription for the workspace.
      # Security: Validates price_id against the SubscriptionPlan allowlist
      # to prevent arbitrary Stripe price IDs from being submitted.
      def trial
        # Validate price_id against known active plans (same as checkout).
        # This prevents attackers from passing arbitrary Stripe price IDs
        # that could create subscriptions to unintended plans or prices.
        plan = SubscriptionPlan.active.find_by(stripe_price_id: params.require(:price_id))
        unless plan
          return render json: {
            error: { code: "invalid_plan", message: "Invalid or inactive subscription plan" }
          }, status: :unprocessable_entity
        end

        service = ::StripeIntegration::BillingService.new(current_workspace)
        subscription = service.start_trial(
          price_id: plan.stripe_price_id,
          trial_days: params.fetch(:trial_days, 14).to_i
        )

        PosthogService.capture(
          distinct_id: current_user.id,
          event: "trial_started",
          properties: { workspace_id: current_workspace.id, plan_id: plan.id, plan_name: plan.name }
        )

        render json: {
          data: { message: "Trial started successfully.", trial_ends_at: subscription.trial_ends_at }
        }, status: :created
      rescue ::StripeIntegration::BillingService::BillingError => e
        render json: { error: { code: "billing_error", message: e.message } }, status: :unprocessable_entity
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

      # Serializes a subscription plan into a consistent hash format.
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

      # Computes current workspace usage against plan quotas.
      def usage_data
        quota = current_workspace.usage_quota
        return {} unless quota
        ai_logs = current_workspace.ai_usage_logs.this_month
        {
          members_used: current_workspace.active_member_count,
          members_limit: quota.limit_for("members"),
          integrations_used: current_workspace.integrations.active_integrations.count,
          integrations_limit: quota.limit_for("integrations"),
          drafts_used: current_workspace.feature_usages.find_by(feature: "drafts")&.current_count || 0,
          drafts_limit: quota.limit_for("drafts"),
          ai_requests_used: ai_logs.count,
          ai_requests_limit: quota.limit_for("ai_generations"),
          total_tokens: ai_logs.sum(:input_tokens) + ai_logs.sum(:output_tokens)
        }
      end

      # Computes per-member AI usage data for the team usage breakdown.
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

      # Returns the configured frontend URL for redirect callbacks.
      def frontend_url
        ENV.fetch("FRONTEND_URL", "http://localhost:5173")
      end
    end
  end
end
