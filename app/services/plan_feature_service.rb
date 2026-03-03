# frozen_string_literal: true

class PlanFeatureService
  PLAN_FEATURES = {
    "free" => {
      ai_content_generation: true,
      avatar_chat: false,
      pixel_tracking: false,
      linkedin_messaging: false,
      api_access: false,
      max_members: 5,
      max_ai_tokens_per_month: 50_000,
      max_campaigns: 3,
      conversation_retention_days: 7
    },
    "team" => {
      ai_content_generation: true,
      avatar_chat: true,
      pixel_tracking: true,
      linkedin_messaging: true,
      api_access: true,
      max_members: 25,
      max_ai_tokens_per_month: 1_000_000,
      max_campaigns: nil, # unlimited
      conversation_retention_days: nil # indefinite
    },
    "custom" => {
      ai_content_generation: true,
      avatar_chat: true,
      pixel_tracking: true,
      linkedin_messaging: true,
      api_access: true,
      max_members: nil, # unlimited
      max_ai_tokens_per_month: nil, # unlimited
      max_campaigns: nil, # unlimited
      conversation_retention_days: nil # indefinite
    }
  }.freeze

  def initialize(workspace)
    @workspace = workspace
  end

  def features
    plan_features = PLAN_FEATURES[current_plan_slug] || PLAN_FEATURES["free"]

    # When manually overridden, user_count on the subscription acts as the enforced member cap
    sub = @workspace.workspace_subscription
    if sub&.manual_override? && sub.user_count > 0
      plan_features = plan_features.merge(max_members: sub.user_count)
    end

    plan_features
  end

  def feature_enabled?(feature)
    features[feature.to_sym] == true
  end

  def within_limit?(feature, current_count)
    limit = features["max_#{feature}".to_sym]
    limit.nil? || current_count < limit
  end

  def usage_summary
    {
      members: active_members_count,
      ai_tokens_this_month: current_month_tokens,
      campaigns: active_campaigns_count
    }
  end

  def current_plan_slug
    @workspace.workspace_subscription&.subscription_plan&.slug || "free"
  end

  private

  def active_members_count
    @workspace.workspace_memberships.where(status: :active).count
  end

  def active_campaigns_count
    @workspace.campaigns.where(status: :active).count
  end

  def current_month_tokens
    start_of_month = Time.current.beginning_of_month
    end_of_month = Time.current.end_of_month

    @workspace.ai_usage_logs
      .where(created_at: start_of_month..end_of_month)
      .sum("COALESCE(input_tokens, 0) + COALESCE(output_tokens, 0)")
  end
end

