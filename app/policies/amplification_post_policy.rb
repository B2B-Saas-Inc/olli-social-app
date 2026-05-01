# frozen_string_literal: true

class AmplificationPostPolicy < ApplicationPolicy
  def index?
    member_or_above?
  end

  def show?
    member_or_above?
  end

  # NOTE: The Billable concern on Api::V1::BaseController enforces an active
  # subscription at the middleware level (before_action :enforce_active_subscription),
  # so this check is defense-in-depth. Amplification is a plan-gated module feature
  # controlled by feature flags; this policy check ensures posts cannot be created
  # without an active or trialing subscription even if the middleware is bypassed.
  def create?
    return false unless workspace&.workspace_subscription&.active? || workspace&.workspace_subscription&.trialing?

    member_or_above?
  end

  def destroy?
    return true if user.superadmin?
    return true if record.submitted_by_id == user.id
    return true if admin?

    false
  end

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.where(workspace_id: workspace.id)
    end
  end
end
