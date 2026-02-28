# frozen_string_literal: true

class NotificationPolicy < ApplicationPolicy
  def index?
    true # Users see their own notifications (scoped in controller)
  end

  def show?
    record.user_id == user.id
  end

  def update?
    record.user_id == user.id # Users can mark their own notifications read
  end

  def destroy?
    record.user_id == user.id || admin?
  end

  class Scope < Scope
    def resolve
      scope.where(user_id: user.id)
    end
  end
end

