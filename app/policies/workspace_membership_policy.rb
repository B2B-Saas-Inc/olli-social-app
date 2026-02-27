class WorkspaceMembershipPolicy < ApplicationPolicy
def show?
workspace_member? || superadmin?
end

def update?
workspace_admin?
end

def destroy?
# Admins can remove anyone, members can only remove themselves
workspace_admin? || record.user_id == user.id
end

private

def workspace_membership
@workspace_membership ||= user.membership_for(record.workspace)
end
end

