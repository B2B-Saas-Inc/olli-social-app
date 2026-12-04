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
        assigned_user_ids.each do |uid|
          next if uid == user.id

          assigned_user = User.find_by(id: uid)
          next unless assigned_user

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
    if assigned_user_ids
      campaign.campaign_assignments.delete_all
      assigned_user_ids.each { |uid| campaign.campaign_assignments.create!(user_id: uid) }
    end

    if team_ids
      campaign.campaign_teams.delete_all
      team_ids.each { |tid| campaign.campaign_teams.create!(team_id: tid) }
    end

    if product_ids
      campaign.campaign_products.delete_all
      product_ids.each { |pid| campaign.campaign_products.create!(product_id: pid) }
    end

    if icp_ids
      CampaignICP.where(campaign_id: campaign.id).delete_all
      icp_ids.each { |iid| CampaignICP.create!(campaign_id: campaign.id, icp_id: iid) }
    end

    return unless industry_ids

    CampaignIndustry.where(campaign_id: campaign.id).delete_all
    industry_ids.each { |iid| CampaignIndustry.create!(campaign_id: campaign.id, industry_id: iid) }
  end
end
