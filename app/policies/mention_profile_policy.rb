# frozen_string_literal: true

# Anyone who can write posts in the workspace can tag people in them.
class MentionProfilePolicy < ApplicationPolicy
  def index?
    member_or_above?
  end

  def create?
    member_or_above?
  end

  class Scope < Scope
    def resolve
      scope.all
    end
  end
end
