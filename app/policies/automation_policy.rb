# frozen_string_literal: true

# Automations (spec 7.4, 12.2). Members see the list, the forms and the runs,
# read-only; admins create, change, turn on or off, test and delete them.
class AutomationPolicy < ApplicationPolicy
  def index? = member_or_above?
  def show? = member_or_above?
  def runs? = member_or_above?
  def create? = admin?
  def update? = admin?
  def destroy? = admin?
  def enable? = admin?
  def disable? = admin?
  def test? = admin?
  def rotate_secret? = admin?

  class Scope < Scope
    def resolve = scope.all
  end
end
