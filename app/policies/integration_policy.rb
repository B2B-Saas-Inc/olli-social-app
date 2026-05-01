# frozen_string_literal: true

class IntegrationPolicy < ApplicationPolicy
  def index?
    member_or_above?
  end

  def show?
    member_or_above?
  end

  # NOTE: The Billable concern on Api::V1::BaseController enforces an active
  # subscription at the middleware level (before_action :enforce_active_subscription),
  # so this check is defense-in-depth. Some integrations (e.g. LinkedIn messaging)
  # are plan-gated features; this ensures integrations cannot be created without
  # an active or trialing subscription.
  def create?
    return false unless workspace&.workspace_subscription&.active? || workspace&.workspace_subscription&.trialing?

    admin?
  end

  def update?
    admin? || record.user_id == user.id
  end

  def destroy?
    admin? || record.user_id == user.id
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
