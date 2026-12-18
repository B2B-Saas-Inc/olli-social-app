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
            billing_interval: subscription&.billing_interval,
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
          price_id: requested_price_id,
          success_url: "#{frontend_url}/billing?status=success",
          cancel_url: "#{frontend_url}/billing"
        )

        PosthogService.capture(
          distinct_id: current_user.id,
          event: "checkout_started",
          properties: { workspace_id: current_workspace.id, price_id: requested_price_id }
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
        subscription = service.start_trial(plan: plan, price_id: requested_price_id)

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

      # The plan sold at `price_id`, monthly or yearly, if it is a paid one on
      # sale: Stripe would subscribe to any price in the account.
      def plan_on_sale
        SubscriptionPlan.active.paid.sold_at(requested_price_id).first
      end

      # Requiring it keeps a missing one from matching a plan that has no price.
      def requested_price_id
        params.require(:price_id).to_s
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
          stripe_price_id: plan.stripe_price_id,
          annual_stripe_price_id: plan.annual_stripe_price_id,
          annual_price_cents: plan.annual_price_cents,
          seat_pricing: seat_pricing(plan)
        }
      end

      # What each price charges per seat, read from Stripe rather than kept
      # here, so the page shows what Stripe will bill.
      def seat_pricing(plan)
        return if plan.free? || plan.stripe_price_id.blank?

        { month: StripeIntegration::SeatPrice.for(plan.stripe_price_id),
          year: StripeIntegration::SeatPrice.for(plan.annual_stripe_price_id) }
      end

      # The seat and AI request limits are the ones enforced, with -1 or nil
      # shown by the web app as unlimited. The others are only stored on the plan.
      def usage_data
        enforced = PlanFeatureService.new(current_workspace).features
        stored = current_workspace.workspace_subscription&.subscription_plan&.limits.to_h
        ai_logs = current_workspace.ai_usage_logs.this_month
        {
          members_used: current_workspace.active_member_count,
          members_limit: enforced[:max_members],
          integrations_used: current_workspace.integrations.active_integrations.count,
          integrations_limit: stored["integrations"],
          drafts_used: current_workspace.feature_usages.find_by(feature: "drafts")&.current_count || 0,
          drafts_limit: stored["drafts"],
          ai_requests_used: ai_logs.count,
          ai_requests_limit: enforced[:max_ai_requests_per_month],
          total_tokens: ai_logs.sum(:input_tokens) + ai_logs.sum(:output_tokens)
        }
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
