class SupportTicketPolicy < ApplicationPolicy
def show?
record.user_id == user.id || workspace_admin?
end

def create?
workspace_member?
end

def update?
workspace_admin?
end

def destroy?
workspace_admin?
end
end

