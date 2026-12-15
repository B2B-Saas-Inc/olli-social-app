# frozen_string_literal: true

# Who may do what in the Feed (spec 12.1). Members read and clip; admins
# approve, dismiss, restore and pin. A member may dismiss their own clip while
# it waits. Members see their own waiting clips, not other people's.
class FeedItemPolicy < ApplicationPolicy
  def index? = member_or_above?
  def create? = member_or_above?
  def preview? = member_or_above?
  def image? = show?

  def show?
    return false unless member_or_above?
    return true if admin? || record.approved?

    record.submitted_by_id == user.id && !record.dismissed?
  end

  def approve? = admin?
  def restore? = admin?
  def pin? = admin?
  def unpin? = admin?

  def dismiss?
    return true if admin?

    member_or_above? && record.pending? && record.submitted_by_id == user.id
  end

  # The approval settings: anyone reads them, admins change them.
  def settings? = member_or_above?
  def update_settings? = admin?
end
