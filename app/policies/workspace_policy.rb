# frozen_string_literal: true

class WorkspacePolicy < ApplicationPolicy
  def index?
    true # Users can list their own workspaces
  end

  def show?
    member_or_above?
  end

  def create?
    true # Any authenticated user can create a workspace
  end

  def update?
    admin?
  end

  def destroy?
    owner? || user.superadmin?
  end

  # Alias for admin-level access checks used by incentive_rewards,
  # point_redemptions, and other controllers that gate write actions.
  def manage?
    admin?
  end

  class Scope < Scope
    def resolve
      scope.joins(:workspace_memberships)
           .where(workspace_memberships: { user_id: user.id, status: :active })
    end
  end

  private

  def workspace
    record
  end
end
