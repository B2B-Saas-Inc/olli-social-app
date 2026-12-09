# frozen_string_literal: true

class PlanFeatureService
  PLAN_FEATURES = {
    "free" => {
      ai_content_generation: true,
      avatar_chat: false,
      pixel_tracking: false,
      linkedin_messaging: false,
      x_publishing: false, # X bills Olli for every API call
      branded_short_links: false, # each domain needs its own certificate
      studio: false,
      remove_olli_signoff: false, # Free posts end with Social::Signoff::TEXT
      bio_scheduling: false, # scheduled and expiring Link in bio links
      max_bio_links: 30,
      bio_analytics_days: 30, # how far back Link in bio analytics goes; nil is all
      api_access: false,
      max_members: 1,
      max_ai_requests_per_month: 100,
      max_campaigns: 1,
      conversation_retention_days: 7
    },
    "team" => {
      ai_content_generation: true,
      avatar_chat: true,
      pixel_tracking: true,
      linkedin_messaging: true,
      x_publishing: true,
      branded_short_links: true,
      studio: true,
      remove_olli_signoff: true,
      bio_scheduling: true,
      max_bio_links: 100,
      bio_analytics_days: nil,
      api_access: true,
      max_members: 3, # plus the seats Stripe bills beyond these
      max_ai_requests_per_month: 5_000,
      max_campaigns: 5,
      conversation_retention_days: nil # indefinite
    },
    "custom" => {
      ai_content_generation: true,
      avatar_chat: true,
      pixel_tracking: true,
      linkedin_messaging: true,
      x_publishing: true,
      branded_short_links: true,
      studio: true,
      remove_olli_signoff: true,
      bio_scheduling: true,
      max_bio_links: nil,
      bio_analytics_days: nil,
      api_access: true,
      max_members: nil, # unlimited
      max_ai_requests_per_month: nil, # unlimited
      max_campaigns: nil, # unlimited
      conversation_retention_days: nil # indefinite
    }
  }.freeze

  # The names under which a plan's stored limits override the ones above.
  STORED_LIMITS = {
    "members" => :max_members,
    "campaigns" => :max_campaigns,
    "ai_generations" => :max_ai_requests_per_month
  }.freeze

  def initialize(workspace)
    @workspace = workspace
  end

  # A workspace's gates and limits. A nil limit is unlimited.
  def features
    # Some authenticated paths (e.g. profile API key management) call this
    # service without a workspace context. Fall back to free-plan defaults
    # rather than raising NoMethodError on nil#workspace_subscription.
    return features_for(nil) if @workspace.nil?

    subscription = @workspace.workspace_subscription
    plan_features = features_for(subscription&.subscription_plan)
    return plan_features unless subscription

    plan_features.merge(max_members: subscription.seat_cap(plan_features[:max_members]))
  end

  def feature_enabled?(feature)
    features[feature.to_sym] == true
  end

  def within_limit?(feature, current_count)
    limit = features[:"max_#{feature}"]
    limit.nil? || current_count < limit
  end

  def usage_summary
    {
      members: active_members_count,
      ai_requests_this_month: ai_requests_this_month,
      ai_tokens_this_month: current_month_tokens,
      campaigns: active_campaigns_count
    }
  end

  def active_members_count
    @workspace.workspace_memberships.where(status: :active).count
  end

  def active_campaigns_count
    @workspace.campaigns.where(status: :active).count
  end

  def ai_requests_this_month
    @workspace.ai_usage_logs.this_month.count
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

  # A plan's gates come from the table above, by slug. Its limits do too, unless
  # the stored plan sets them. The stored feature list is not read: it names the
  # billing page's bullets, not these gates.
  def features_for(plan)
    defaults = PLAN_FEATURES[plan&.slug&.downcase] || PLAN_FEATURES["free"]
    defaults.merge(stored_limits(plan))
  end

  private

  # -1 or null stores "unlimited". A value that is not a number is ignored.
  def stored_limits(plan)
    stored = plan&.limits.to_h

    STORED_LIMITS.each_with_object({}) do |(name, key), limits|
      next unless stored.key?(name)

      value = stored[name]
      number = Integer(value.to_s, exception: false)
      limits[key] = (number unless number&.negative?) if value.nil? || number
    end
  end

  def current_month_tokens
    @workspace.ai_usage_logs
              .this_month
              .sum("COALESCE(input_tokens, 0) + COALESCE(output_tokens, 0)")
  end
end
