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
    return current_membership&.role_admin? || current_membership&.role_member? if record.newsletter_key_id

    admin? || record.user_id == user.id
  end

  def destroy?
    admin? || record.user_id == user.id
  end

  # Non-CRUD actions used by DraftPublishingController

  # A draft waiting for approval goes out only through someone who may approve
  # it; doing so approves it.
  def publish_now?
    !record.newsletter_key_id && member_or_above? && (record.approval_state != "waiting" || approve?)
  end

  def schedule?
    !record.newsletter_key_id && member_or_above? && (record.approval_state != "waiting" || approve?)
  end

  # Asking the scheduling agent for a time: whoever may schedule it.
  def suggest_time? = schedule?

  # A held automation's draft is approved by an admin (spec 11.5). A draft the
  # agents wrote goes out under its author's name on the author's own account,
  # so only its author approves it.
  def approve?
    return false if record.newsletter_key_id || !member_or_above?
    return record.user_id == user.id if record.agent_written?

    admin?
  end

  # Turning a draft down posts nothing, so an admin may also reject one the
  # agents wrote for someone else.
  def reject?
    return false if record.newsletter_key_id || !member_or_above?

    admin? || (record.agent_written? && record.user_id == user.id)
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
