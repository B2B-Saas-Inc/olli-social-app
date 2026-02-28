# frozen_string_literal: true

class AmplificationPostPolicy < ApplicationPolicy
  def index?
    member_or_above?
  end

  def show?
    member_or_above?
  end

  def create?
    member_or_above?
  end

  def destroy?
    return true if user.superadmin?
    return true if record.submitted_by_id == user.id
    return true if admin?
    false
  end

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(workspace_id: workspace.id)
    end
  end
end
