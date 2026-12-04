class WorkspaceService
  attr_reader :user

  def initialize(user)
    @user = user
  end

  def create_workspace(params)
    ActiveRecord::Base.transaction do
      workspace = Workspace.new(params.merge(owner: user))

      return { success: false, error: "Workspace creation failed.", details: workspace.errors.full_messages } unless workspace.save

      # Create owner membership
      WorkspaceMembership.create!(
        user: user,
        workspace: workspace,
        role: :admin,
        status: :active,
        joined_at: Time.current
      )

      # Every workspace must have a subscription — raise if free plan is missing (seeds not run)
      free_plan = SubscriptionPlan.find_by!(slug: "free")
      WorkspaceSubscription.create!(
        workspace: workspace,
        subscription_plan: free_plan,
        status: :active,
        current_period_start: Time.current.beginning_of_month,
        current_period_end: Time.current.end_of_month,
        user_count: 1,
        price_per_user_cents: 0
      )

      UsageQuota.create!(
        workspace: workspace,
        subscription_plan: free_plan,
        limits: free_plan.limits
      )

      # Initialize onboarding
      OnboardingState.create!(
        user: user,
        workspace: workspace,
        steps: OnboardingState::DEFAULT_STEPS.merge("workspace_created" => true)
      )

      { success: true, workspace: workspace }
    end
  rescue ActiveRecord::RecordInvalid => e
    { success: false, error: e.message }
  end

  def invite_member(workspace:, email:, role: "member")
    # Check if user is already a member
    existing_user = User.find_by(email: email)
    if existing_user && WorkspaceMembership.exists?(user: existing_user, workspace: workspace)
      return { success: false, error: "User is already a member of this workspace." }
    end

    # Check for existing pending invitation
    if workspace.workspace_invitations.pending.exists?(email: email)
      return { success: false, error: "An invitation has already been sent to this email." }
    end

    invitation = workspace.workspace_invitations.build(
      email: email,
      role: role,
      invited_by_id: user.id
    )

    if invitation.save
      WorkspaceMailer.invitation(invitation).deliver_later

      { success: true, invitation: invitation }
    else
      { success: false, error: "Invitation failed.", details: invitation.errors.full_messages }
    end
  end

  def remove_member(workspace:, membership:)
    return { success: false, error: "Cannot remove the workspace owner." } if membership.user_id == workspace.owner_id

    membership.destroy!
    { success: true }
  end

  # A settings update changes only the keys it names: each is replaced whole and
  # the others stay stored. The row is locked so that two updates naming
  # different keys cannot overwrite each other.
  def update_workspace(workspace:, attributes:)
    attributes = attributes.to_h

    workspace.with_lock do
      attributes[:settings] = workspace.settings.merge(attributes[:settings]) if attributes.key?(:settings)
      workspace.update(attributes)
    end
  end
end
