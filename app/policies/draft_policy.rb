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

  # A draft waiting for approval (spec 11.5) goes out only through an admin.
  def publish_now?
    !record.newsletter_key_id && member_or_above? && (record.approval_state != "waiting" || admin?)
  end

  def schedule?
    !record.newsletter_key_id && member_or_above? && (record.approval_state != "waiting" || admin?)
  end

  # Asking the scheduling agent for a time: whoever may schedule it.
  def suggest_time? = schedule?

  # Approving a draft a held automation wrote.
  def approve?
    !record.newsletter_key_id && admin?
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
