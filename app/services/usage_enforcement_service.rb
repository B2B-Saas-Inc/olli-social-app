# frozen_string_literal: true

class UsageEnforcementService
  class QuotaExceededError < StandardError; end
  class FeatureNotAvailableError < StandardError; end
  class MemberLimitError < StandardError; end
  class CampaignLimitError < StandardError; end

  def initialize(workspace)
    @workspace = workspace
    @plan_service = PlanFeatureService.new(workspace)
  end

  # Raises QuotaExceededError if workspace has exceeded monthly AI token limit
  def check_ai_token_quota!
    limit = @plan_service.features[:max_ai_tokens_per_month]
    return if limit.nil? # unlimited

    current_usage = @plan_service.usage_summary[:ai_tokens_this_month]

    return unless current_usage >= limit

    raise QuotaExceededError,
          "AI token quota exceeded. You have used #{current_usage.to_fs(:delimited)} of #{limit.to_fs(:delimited)} tokens this month. Please upgrade your plan for more capacity."
  end

  # Raises MemberLimitError if workspace is at member capacity
  def check_member_limit!
    limit = @plan_service.features[:max_members]
    return if limit.nil? # unlimited

    current_count = @plan_service.usage_summary[:members]

    return unless current_count >= limit

    raise MemberLimitError,
          "Member limit reached. Your #{@plan_service.current_plan_slug} plan allows #{limit} members. Please upgrade to add more team members."
  end

  # Raises CampaignLimitError if workspace is at campaign capacity
  def check_campaign_limit!
    limit = @plan_service.features[:max_campaigns]
    return if limit.nil? # unlimited

    current_count = @plan_service.usage_summary[:campaigns]

    return unless current_count >= limit

    raise CampaignLimitError,
          "Campaign limit reached. Your #{@plan_service.current_plan_slug} plan allows #{limit} active campaigns. Please upgrade or archive existing campaigns."
  end

  # Raises FeatureNotAvailableError if the feature is not included in the plan
  def check_feature_access!(feature)
    return if @plan_service.feature_enabled?(feature)

    raise FeatureNotAvailableError,
          "#{feature.to_s.humanize} is not available on your #{@plan_service.current_plan_slug} plan. Please upgrade to access this feature."
  end
end
