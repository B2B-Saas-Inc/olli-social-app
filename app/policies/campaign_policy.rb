class CampaignPolicy < ApplicationPolicy
def show?
workspace_member? || superadmin?
end

def create?
workspace_member?
end

def update?
workspace_admin? || record.created_by_id == user.id
end

def destroy?
workspace_admin? || record.created_by_id == user.id
end
end

