# frozen_string_literal: true

class RssFeedPolicy < ApplicationPolicy
  def index?   = member_or_above?
  def show?    = member_or_above?
  def create?  = admin?
  def update?  = admin?
  def destroy? = admin?
  def sync?    = admin?

  class Scope < Scope
    def resolve = scope.all
  end
end
