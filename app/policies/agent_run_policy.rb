# frozen_string_literal: true

# Agent runs a person started. Every member may start one that writes as
# themselves; admins may write as any member, and see every run.
class AgentRunPolicy < ApplicationPolicy
  def index? = member_or_above?
  def create? = member_or_above?
  def show? = admin? || record.user_id == user.id
  def see_all? = admin?

  # Whether the person may have agents write as these users.
  def write_as?(authors)
    admin? || authors.all? { |author| author.id == user.id }
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
