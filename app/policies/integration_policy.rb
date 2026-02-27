class IntegrationPolicy < ApplicationPolicy
def show?
workspace_member? || superadmin?
end

def create?
workspace_admin?
end

def update?
workspace_admin? || record.user_id == user.id
end

def destroy?
workspace_admin? || record.user_id == user.id
end
end

