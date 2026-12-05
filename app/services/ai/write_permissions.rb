# frozen_string_literal: true

module Ai
  # Who may change campaigns, drafts and ICPs through the avatar, shared by
  # AvatarToolRegistry and AvatarTools. Each question goes to the policy the REST
  # endpoint authorizes the same change with. Membership and the workspace-wide
  # subscription check are made on the chat request itself, by
  # Api::V1::BaseController.
  #
  # Each method returns the result the tool should answer with instead of making
  # the change, or nil when the user may make it.
  class WritePermissions
    # Targeting details the create_icp tool takes, kept in ICP#criteria.
    ICP_CRITERIA = %i[job_titles company_size seniority_level department pain_points goals].freeze

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def create_campaign_refusal
      refusal_unless CampaignPolicy.new(@user, Campaign.new(workspace: @workspace)).create?,
                     "Only a workspace admin can create campaigns, and the workspace needs an active subscription."
    end

    def update_campaign_refusal(campaign)
      refusal_unless CampaignPolicy.new(@user, campaign).update?, "Only a workspace admin can change campaigns."
    end

    # Archiving is how the avatar deletes a campaign.
    def archive_campaign_refusal(campaign)
      refusal_unless CampaignPolicy.new(@user, campaign).destroy?, "Only a workspace admin can archive campaigns."
    end

    def update_draft_refusal(draft)
      refusal_unless DraftPolicy.new(@user, draft).update?,
                     "You can only change your own drafts, unless you are a workspace admin."
    end

    def delete_draft_refusal(draft)
      refusal_unless DraftPolicy.new(@user, draft).destroy?,
                     "You can only delete your own drafts, unless you are a workspace admin."
    end

    def create_icp_refusal
      refusal_unless ICPPolicy.new(@user, ICP.new(workspace: @workspace)).create?,
                     "Only a workspace admin can create ICPs."
    end

    private

    def refusal_unless(allowed, message)
      { success: false, errors: [message] } unless allowed
    end
  end
end
