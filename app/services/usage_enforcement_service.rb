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

  # Raises QuotaExceededError if the month's AI requests are used up
  def check_ai_request_quota!
    limit = @plan_service.features[:max_ai_requests_per_month]
    return if limit.nil? || @plan_service.ai_requests_this_month < limit

    raise QuotaExceededError,
          "You have used all #{limit.to_fs(:delimited)} AI requests your plan includes this month. " \
          "Upgrade your plan for more."
  end

  # Raises MemberLimitError if no seat is free. +held+ counts seats already
  # promised, such as pending invitations.
  def check_member_limit!(held: 0)
    limit = @plan_service.features[:max_members]
    return if limit.nil? || @plan_service.active_members_count + held < limit

    raise MemberLimitError,
          "Every seat is taken: this workspace has #{limit} #{"seat".pluralize(limit)}, counting " \
          "pending invitations. Add seats or upgrade the plan in Billing."
  end

  # Raises CampaignLimitError if no further campaign can be active
  def check_campaign_limit!
    limit = @plan_service.features[:max_campaigns]
    return if limit.nil? || @plan_service.active_campaigns_count < limit

    raise CampaignLimitError,
          "Your plan allows #{limit} active #{"campaign".pluralize(limit)}. " \
          "Complete or archive one, or upgrade your plan."
  end

  # Raises FeatureNotAvailableError if the feature is not included in the plan
  def check_feature_access!(feature)
    return if @plan_service.feature_enabled?(feature)

    raise FeatureNotAvailableError,
          "#{feature.to_s.humanize} is not available on your #{@plan_service.current_plan_slug} plan. Please upgrade to access this feature."
  end
end
