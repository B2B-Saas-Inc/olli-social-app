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
      notify_new_members(campaign, already_told: [])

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

    already_told = live_member_ids(campaign)

    ActiveRecord::Base.transaction do
      return { success: false, error: "Campaign update failed.", details: campaign.errors.full_messages } unless campaign.update(params)

      sync_associations(campaign, assigned_user_ids, team_ids, product_ids, icp_ids, industry_ids)
      notify_new_members(campaign, already_told: already_told)
      # An edit of only these lists changes no column of the campaign itself.
      BroadcastService.announce_activity(workspace_id: campaign.workspace_id, event_type: "campaign_updated",
                                         id: campaign.id)

      { success: true, campaign: campaign.reload }
    end
  rescue ActiveRecord::RecordInvalid => e
    { success: false, error: e.message }
  end

  private

  # The people told about the campaign so far: its members while it is active.
  # Nobody hears about a draft until it goes live.
  def live_member_ids(campaign)
    campaign.status_active? ? campaign.member_ids : []
  end

  # Tells each person newly on a live campaign, through one of its teams or a
  # direct assignment, that they are on it. The person making the change is
  # not told.
  def notify_new_members(campaign, already_told:)
    new_ids = live_member_ids(campaign) - already_told - [user.id]
    return if new_ids.empty?

    notifications = NotificationService.new(workspace: workspace)
    User.where(id: new_ids).find_each do |member|
      notifications.campaign_assigned(campaign: campaign, user: member, assigned_by: user)
    end
  rescue StandardError => e
    Rails.logger.error("[CampaignService] Failed to send assignment notifications: #{e.message}")
  end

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
