# frozen_string_literal: true

# Brand fonts belong to the brand kit: every member uses them, admins add and
# remove them, as with the kit itself.
class BrandFontPolicy < ApplicationPolicy
  def file? = member_or_above?
  def create? = admin?
  def destroy? = admin?

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
