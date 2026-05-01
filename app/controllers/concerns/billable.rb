# frozen_string_literal: true

# Billable concern — include in any controller that requires an active subscription
# This provides middleware-level enforcement so individual actions don't need to opt in.
#
# Usage:
#   include Billable
#   require_feature :ai_content_generation  # optional: require specific feature
#
module Billable
  extend ActiveSupport::Concern

  included do
    before_action :enforce_active_subscription
  end

  class_methods do
    def require_feature(feature_name)
      before_action do
        enforce_feature_access(feature_name)
      end
    end
  end

  private

  def enforce_active_subscription
    return unless respond_to?(:current_workspace, true)
    return if current_workspace.nil?

    subscription = current_workspace&.workspace_subscription

    # No subscription record — allow access; feature limits are enforced
    # separately by PlanFeatureService (defaults to free-tier caps).
    return if subscription.nil?

    # Manual-override subscriptions are always treated as active
    # (SysAdmin-assigned plans bypass Stripe billing).
    return if subscription.manual_override?

    return if subscription.active? || subscription.trialing?

    render json: {
      error: "Active subscription required",
      code: "subscription_required",
      upgrade_url: "/billing"
    }, status: :payment_required
  end

  def enforce_feature_access(feature_name)
    return unless respond_to?(:current_workspace, true)
    return if current_workspace.nil?

    service = UsageEnforcementService.new(current_workspace)
    service.check_feature_access!(feature_name)
  rescue UsageEnforcementService::FeatureNotAvailableError => e
    render json: {
      error: e.message,
      code: "feature_not_available",
      upgrade_url: "/billing"
    }, status: :forbidden
  rescue UsageEnforcementService::QuotaExceededError => e
    render json: {
      error: e.message,
      code: "quota_exceeded",
      upgrade_url: "/billing"
    }, status: :forbidden
  end
end
