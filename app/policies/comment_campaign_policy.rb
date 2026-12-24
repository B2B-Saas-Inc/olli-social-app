# frozen_string_literal: true

# Members see campaigns and results; admins change them, because they send
# messages to the public as the company.
class CommentCampaignPolicy < ApplicationPolicy
  def index? = member_or_above?
  def show? = member_or_above?
  def contacts? = member_or_above?
  def posts? = admin?
  def create? = admin?
  def update? = admin?
  def destroy? = admin?
  def enable? = admin?
  def disable? = admin?

  class Scope < Scope
    def resolve = scope.all
  end
end
