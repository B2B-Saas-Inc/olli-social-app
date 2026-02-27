class ApplicationPolicy
attr_reader :user, :record

def initialize(user, record)
@user = user
@record = record
end

def index?
true
end

def show?
true
end

def create?
true
end

def update?
false
end

def destroy?
false
end

private

def superadmin?
user.superadmin?
end

def workspace_membership
return nil unless record.respond_to?(:workspace)
@workspace_membership ||= user.membership_for(record.workspace)
end

def workspace_admin?
superadmin? || workspace_membership&.role_admin?
end

def workspace_member?
workspace_membership&.status_active?
end

class Scope
attr_reader :user, :scope

def initialize(user, scope)  
  @user = user  
  @scope = scope  
end

def resolve  
  scope.all  
end  
end
end

