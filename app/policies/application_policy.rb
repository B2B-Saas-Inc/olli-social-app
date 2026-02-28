# frozen_string_literal: true

class ApplicationPolicy
  attr_reader :user, :record

  def initialize(user, record)
    @user = user
    @record = record
  end

  def index?
    false
  end

  def show?
    false
  end

  def create?
    false
  end

  def new?
    create?
  end

  def update?
    false
  end

  def edit?
    update?
  end

  def destroy?
    false
  end

  private

  def workspace
    if record.respond_to?(:workspace)
      record.workspace
    elsif record.is_a?(Class) && @workspace_override
      @workspace_override
    else
      nil
    end
  end

  def current_membership
    return nil unless workspace
    @current_membership ||= user.workspace_memberships.find_by(workspace: workspace, status: :active)
  end

  def admin?
    current_membership&.role == "admin" || user.superadmin?
  end

  def member_or_above?
    current_membership.present?
  end

  def owner?
    workspace&.owner_id == user.id
  end

  class Scope
    def initialize(user, scope)
      @user = user
      @scope = scope
    end

    def resolve
      raise NoMethodError, "You must define #resolve in #{self.class}"
    end

    private

    attr_reader :user, :scope
  end
end

