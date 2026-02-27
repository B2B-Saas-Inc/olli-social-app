class WorkspacePolicy < ApplicationPolicy
def show?
workspace_member? || superadmin?
end

def create?
true # Any authenticated user can create a workspace
end

def update?
workspace_admin?
end

def destroy?
user.id == record.owner_id || superadmin?
end

class Scope < ApplicationPolicy::Scope
def resolve
if user.superadmin?
scope.all
else
scope.joins(:workspace_memberships)
.where(workspace_memberships: { user_id: user.id, status: :active })
end
end
end
end

