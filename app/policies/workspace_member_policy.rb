# frozen_string_literal: true

# Policy: WorkspaceMemberPolicy
# A lightweight policy for authorizing read-only workspace-scoped actions
# that don't operate on a specific resource (e.g., viewing analytics,
# checking feature flags, loading integrations list).
#
# Used by controllers that need to verify workspace membership but don't
# have a specific resource to authorize against. Pass `current_workspace`
# as the record.
class WorkspaceMemberPolicy < ApplicationPolicy
  # Any authenticated workspace member can view workspace-scoped resources.
  def show?
    member_or_above?
  end

  # Any authenticated workspace member can list workspace-scoped resources.
  def index?
    member_or_above?
  end

  # Only workspace admins can create workspace-scoped resources.
  def create?
    admin?
  end

  # Only workspace admins can update workspace-scoped resources.
  def update?
    admin?
  end

  # Only workspace admins can destroy workspace-scoped resources.
  def destroy?
    admin?
  end

  class Scope < Scope
    # Returns all records scoped to the user's active workspace memberships.
    def resolve
      scope.all
    end
  end

  private

  # Override workspace to use the record directly (it IS the workspace).
  def workspace
    record
  end
end
