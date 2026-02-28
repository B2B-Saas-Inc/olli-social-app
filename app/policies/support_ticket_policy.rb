# frozen_string_literal: true

class SupportTicketPolicy < ApplicationPolicy
  def index?
    member_or_above?
  end

  def show?
    admin? || record.user_id == user.id
  end

  def create?
    member_or_above?
  end

  def update?
    admin? || record.user_id == user.id
  end

  def destroy?
    admin?
  end

  class Scope < Scope
    def resolve
      if user.superadmin?
        scope.all
      else
        scope.where(user_id: user.id)
      end
    end
  end
end

