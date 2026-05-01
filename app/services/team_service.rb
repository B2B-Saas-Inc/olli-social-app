class TeamService
  attr_reader :user, :workspace

  def initialize(user, workspace)
    @user = user
    @workspace = workspace
  end

  def create_team(params)
    team = workspace.teams.build(params)
    team.created_by_id = user.id

    if team.save
      # Add creator as first member
      TeamMembership.create!(team: team, user: user)
      { success: true, team: team }
    else
      { success: false, error: "Team creation failed.", details: team.errors.full_messages }
    end
  end

  def add_member(team:, user_id:)
    member = workspace.members
                      .joins(:workspace_memberships)
                      .where(workspace_memberships: { workspace_id: workspace.id, status: :active })
                      .find(user_id)

    membership = team.team_memberships.build(user: member)

    if membership.save
      { success: true, membership: membership }
    else
      { success: false, error: membership.errors.full_messages.join(", ") }
    end
  rescue ActiveRecord::RecordNotFound
    { success: false, error: "User is not an active member of this workspace." }
  end

  def remove_member(team:, user_id:)
    membership = team.team_memberships.find_by!(user_id: user_id)
    membership.destroy!
    { success: true }
  rescue ActiveRecord::RecordNotFound
    { success: false, error: "User is not a member of this team." }
  end
end
