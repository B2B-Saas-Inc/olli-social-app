class CampaignService
attr_reader :user, :workspace

def initialize(user, workspace)
@user = user
@workspace = workspace
end

def create_campaign(params)
assigned_user_ids = params.delete(:assigned_user_ids) || []
icp_ids = params.delete(:icp_ids) || []
industry_ids = params.delete(:industry_ids) || []

ActiveRecord::Base.transaction do  
  campaign = workspace.campaigns.build(params)  
  campaign.created_by_id = user.id

  unless campaign.save  
    return { success: false, error: "Campaign creation failed.", details: campaign.errors.full_messages }  
  end

  # Create assignments  
  assigned_user_ids.each do |uid|  
    campaign.campaign_assignments.create!(user_id: uid)  
  end

  # Associate ICPs  
  icp_ids.each do |icp_id|  
    campaign.campaign_icps.create!(icp_id: icp_id)  
  end

  # Associate industries  
  industry_ids.each do |ind_id|  
    campaign.campaign_industries.create!(industry_id: ind_id)  
  end

  # Notify assigned users  
  assigned_user_ids.each do |uid|  
    next if uid == user.id  
    NotificationService.notify(  
      user_id: uid,  
      workspace: workspace,  
      type: "campaign_assigned",  
      title: "New Campaign Assignment",  
      body: "You have been assigned to: #{campaign.title}",  
      data: { campaign_id: campaign.id }  
    )  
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
icp_ids = params.delete(:icp_ids)
industry_ids = params.delete(:industry_ids)

ActiveRecord::Base.transaction do  
  unless campaign.update(params)  
    return { success: false, error: "Campaign update failed.", details: campaign.errors.full_messages }  
  end

  # Update assignments if provided  
  if assigned_user_ids  
    campaign.campaign_assignments.destroy_all  
    assigned_user_ids.each do |uid|  
      campaign.campaign_assignments.create!(user_id: uid)  
    end  
  end

  # Update ICPs if provided  
  if icp_ids  
    campaign.campaign_icps.destroy_all  
    icp_ids.each { |iid| campaign.campaign_icps.create!(icp_id: iid) }  
  end

  # Update industries if provided  
  if industry_ids  
    campaign.campaign_industries.destroy_all  
    industry_ids.each { |iid| campaign.campaign_industries.create!(industry_id: iid) }  
  end

  { success: true, campaign: campaign.reload }  
end  
rescue ActiveRecord::RecordInvalid => e
{ success: false, error: e.message }
end
end

