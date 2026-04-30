# frozen_string_literal: true

class DraftPolicy < ApplicationPolicy
  def index?
    member_or_above?
  end

  def show?
    member_or_above?
  end

  def create?
    member_or_above?
  end

  def update?
    admin? || record.user_id == user.id
  end

  def destroy?
    admin? || record.user_id == user.id
  end

  # Non-CRUD actions used by DraftPublishingController

  def publish_now?
    member_or_above?
  end

  def schedule?
    member_or_above?
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
