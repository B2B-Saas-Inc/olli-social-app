class CampaignService
  attr_reader :user, :workspace

  def initialize(user, workspace)
    @user = user
    @workspace = workspace
  end

  def create_campaign(params)
    assigned_user_ids = params.delete(:assigned_user_ids) || []
    team_ids          = params.delete(:team_ids) || []
    product_ids       = params.delete(:product_ids) || []
    icp_ids           = params.delete(:icp_ids) || []
    industry_ids      = params.delete(:industry_ids) || []

    # messaging_snippets arrives as array of ActionController::Parameters
    if params[:messaging_snippets].is_a?(Array)
      params[:messaging_snippets] = params[:messaging_snippets].map do |s|
        s.respond_to?(:to_unsafe_h) ? s.to_unsafe_h : s
      end
    end

    ActiveRecord::Base.transaction do
      campaign = workspace.campaigns.build(params)
      campaign.created_by_id = user.id

      return { success: false, error: "Campaign creation failed.", details: campaign.errors.full_messages } unless campaign.save

      sync_associations(campaign, assigned_user_ids, team_ids, product_ids, icp_ids, industry_ids)

      # Notify assigned users
      begin
        notification_svc = NotificationService.new(workspace: workspace)
        User.where(id: assigned_user_ids).where.not(id: user.id).find_each do |assigned_user|
          notification_svc.campaign_assigned(campaign: campaign, user: assigned_user, assigned_by: user)
        end
      rescue StandardError => e
        Rails.logger.error("[CampaignService] Failed to send assignment notifications: #{e.message}")
      end

      # Track onboarding
      onboarding = OnboardingState.find_by(user: user, workspace: workspace)
      onboarding&.complete_step!("first_campaign_created")

      { success: true, campaign: campaign }
    end
  rescue ActiveRecord::RecordInvalid => e
    { success: false, error: e.message }
  end

  def update_campaign(campaign:, params:)
    assigned_user_ids = params.delete(:assigned_user_ids)
    team_ids          = params.delete(:team_ids)
    product_ids       = params.delete(:product_ids)
    icp_ids           = params.delete(:icp_ids)
    industry_ids      = params.delete(:industry_ids)

    if params[:messaging_snippets].is_a?(Array)
      params[:messaging_snippets] = params[:messaging_snippets].map do |s|
        s.respond_to?(:to_unsafe_h) ? s.to_unsafe_h : s
      end
    end

    ActiveRecord::Base.transaction do
      return { success: false, error: "Campaign update failed.", details: campaign.errors.full_messages } unless campaign.update(params)

      sync_associations(campaign, assigned_user_ids, team_ids, product_ids, icp_ids, industry_ids)
      # An edit of only these lists changes no column of the campaign itself.
      BroadcastService.announce_activity(workspace_id: campaign.workspace_id, event_type: "campaign_updated",
                                         id: campaign.id)

      { success: true, campaign: campaign.reload }
    end
  rescue ActiveRecord::RecordInvalid => e
    { success: false, error: e.message }
  end

  private

  def sync_associations(campaign, assigned_user_ids, team_ids, product_ids, icp_ids, industry_ids)
    replace_links(campaign.campaign_assignments, :user_id, assigned_user_ids)
    replace_links(campaign.campaign_teams, :team_id, team_ids)
    replace_links(campaign.campaign_products, :product_id, product_ids)
    replace_links(campaign.campaign_icps, :icp_id, icp_ids)
    replace_links(campaign.campaign_industries, :industry_id, industry_ids)
  end

  # Makes the links match the list, or leaves them alone without one. Links that
  # stay are not rewritten, so someone assigned before leaving the workspace
  # survives a save of the whole list. New links are validated.
  def replace_links(links, key, ids)
    return unless ids

    links.where.not(key => ids).delete_all
    ids.each { |id| links.exists?(key => id) || links.create!(key => id) }
  end
end
