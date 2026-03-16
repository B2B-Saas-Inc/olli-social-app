# frozen_string_literal: true

class ComposePromptPolicy < ApplicationPolicy
  def index?
    member_or_above?
  end

  def create?
    admin?
  end

  def update?
    admin?
  end

  def destroy?
    admin?
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
