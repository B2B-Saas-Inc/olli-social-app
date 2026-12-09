# frozen_string_literal: true

# Every member uses a workspace's templates; the maker or an admin changes them.
class StudioTemplatePolicy < ApplicationPolicy
  def index? = member_or_above?
  def show? = member_or_above?
  def create? = member_or_above?
  def render? = member_or_above?
  def suggest_copy? = member_or_above?

  def update?
    admin? || (member_or_above? && record.created_by_id == user.id)
  end

  def destroy? = update?
  def retry? = update?

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
