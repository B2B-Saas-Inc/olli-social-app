# frozen_string_literal: true

class CampaignPolicy < ApplicationPolicy
  def index?
    member_or_above?
  end

  def show?
    member_or_above?
  end

  # NOTE: The Billable concern on Api::V1::BaseController enforces an active
  # subscription at the middleware level (before_action :enforce_active_subscription),
  # so this check is defense-in-depth. If the Billable middleware is ever skipped or
  # the policy is used outside a controller context, this ensures campaigns cannot
  # be created without an active or trialing subscription.
  def create?
    return false unless workspace&.workspace_subscription&.active? || workspace&.workspace_subscription&.trialing?

    admin?
  end

  def update?
    admin?
  end

  def destroy?
    admin?
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
