# frozen_string_literal: true

class AssetPolicy < ApplicationPolicy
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
    admin? || record.uploaded_by_id == user.id
  end

  def destroy?
    admin? || record.uploaded_by_id == user.id
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end

