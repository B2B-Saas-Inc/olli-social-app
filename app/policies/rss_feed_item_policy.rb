# frozen_string_literal: true

class RssFeedItemPolicy < ApplicationPolicy
  def index? = member_or_above?
  def show?  = member_or_above?

  class Scope < Scope
    def resolve = scope.all
  end
end
