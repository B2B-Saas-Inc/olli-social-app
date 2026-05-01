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
    # Some authenticated paths (e.g. profile API key management) call this
    # service without a workspace context. Fall back to free-plan defaults
    # rather than raising NoMethodError on nil#workspace_subscription.
    return features_for(nil) if @workspace.nil?

    plan = @workspace.workspace_subscription&.subscription_plan
    plan_features = features_for(plan)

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
    @workspace.workspace_subscription&.subscription_plan&.slug&.downcase || "free"
  end

  # Public aliases used by PlanFeaturesController#show
  def plan_slug
    current_plan_slug
  end

  def plan_name
    @workspace.workspace_subscription&.subscription_plan&.name || current_plan_slug.titleize
  end

  # Prefer DB-driven features; fall back to hardcoded constant
  def features_for(plan)
    db_features = plan.respond_to?(:features) ? plan.features : nil
    db_limits = plan.respond_to?(:limits) ? plan.limits : nil

    if db_features.present? || db_limits.present?
      {
        features: (db_features || {}).with_indifferent_access,
        limits: (db_limits || {}).with_indifferent_access
      }.then { |data| merge_db_features(data) }
    else
      PLAN_FEATURES[plan&.slug&.downcase] || PLAN_FEATURES["free"]
    end
  rescue NoMethodError
    # plan is nil or doesn't respond to expected methods
    PLAN_FEATURES[current_plan_slug] || PLAN_FEATURES["free"]
  end

  private

  # Merge DB features and limits into a single flat hash matching the
  # PLAN_FEATURES constant structure so feature_enabled? and within_limit?
  # continue to work without changes.
  def merge_db_features(data)
    merged = {}.with_indifferent_access

    # DB features column stores an array of enabled feature names, e.g.
    # ["ai_content_generation", "avatar_chat", "pixel_tracking"]
    # Convert to boolean hash entries.
    features = data[:features]
    if features.is_a?(Array)
      features.each { |f| merged[f.to_sym] = true }
    elsif features.is_a?(Hash)
      features.each { |k, v| merged[k.to_sym] = v }
    end

    # DB limits column stores a hash of limit names to values, e.g.
    # {"max_members": 25, "max_ai_tokens_per_month": 1000000}
    limits = data[:limits]
    if limits.is_a?(Hash)
      limits.each { |k, v| merged[k.to_sym] = v }
    end

    merged
  end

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
