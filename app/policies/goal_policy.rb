# frozen_string_literal: true

# Goals are personal (spec 9.1, D3): only the person they belong to, as an
# active member of the workspace, can read or change them. Admins and
# superadmins cannot, and an API key acts as its owner.
class GoalPolicy < ApplicationPolicy
  def index? = member_or_above?
  def create? = own_goal?
  def update? = own_goal?
  def destroy? = own_goal?

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(user_id: user&.id)
    end
  end

  private

  def own_goal? = member_or_above? && record.user_id == user.id
end
