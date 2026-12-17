# frozen_string_literal: true

# The agents' shared context. Every member reads it and looks after the notes
# about themselves (their voice card, their own rules); admins look after the
# workspace's notes and approve what agents propose.
class ContextEntryPolicy < ApplicationPolicy
  def index? = member_or_above?
  def history? = member_or_above?
  def refresh_voice? = member_or_above?
  def refresh_insights? = admin?
  def create? = own? ? member_or_above? : admin?
  def update? = create?
  def destroy? = create?
  def approve? = admin?
  def reject? = admin?

  private

  def own?
    record.author_id.present? && record.author_id == user.id
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
