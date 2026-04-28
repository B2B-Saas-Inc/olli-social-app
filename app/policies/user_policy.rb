# frozen_string_literal: true

# Policy: UserPolicy
# Authorizes actions on the current user's own profile.
# Users can only view, update, and delete their own profile.
class UserPolicy < ApplicationPolicy
  # Users can view their own profile.
  def show?
    record == user
  end

  # Users can update their own profile.
  def update?
    record == user
  end

  # Users can delete their own account.
  def destroy?
    record == user
  end

  class Scope < Scope
    def resolve
      scope.where(id: user.id)
    end
  end
end
