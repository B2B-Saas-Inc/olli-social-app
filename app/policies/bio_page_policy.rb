# frozen_string_literal: true

# Everyone in a workspace sees its Link in bio page and its numbers; admins edit
# the workspace's page.
class BioPagePolicy < ApplicationPolicy
  def show? = member_or_above?
  def index? = member_or_above?
  def analytics? = member_or_above?
  def handle_check? = member_or_above?
  def create? = admin?
  def update? = admin?
  def destroy? = admin?

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
