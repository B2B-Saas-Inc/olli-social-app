class TeamPolicy < ApplicationPolicy
def show?
workspace_member? || superadmin?
end

def create?
workspace_admin?
end

def update?
workspace_admin?
end

def destroy?
workspace_admin?
end
end

