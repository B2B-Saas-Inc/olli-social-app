# frozen_string_literal: true

class WorkspaceMembershipPolicy < ApplicationPolicy
  def index?
    member_or_above?
  end

  def show?
    member_or_above?
  end

  def update?
    admin? && record.user_id != user.id # Admins can update others, not themselves
  end

  def destroy?
    admin? || record.user_id == user.id # Admins can remove others, users can leave
  end
end

