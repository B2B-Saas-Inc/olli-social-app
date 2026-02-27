class NotificationPolicy < ApplicationPolicy
def show?
record.user_id == user.id || superadmin?
end

def update?
record.user_id == user.id
end

def destroy?
record.user_id == user.id || superadmin?
end
end

